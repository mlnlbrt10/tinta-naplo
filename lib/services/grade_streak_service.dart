import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'school_year_schedule_service.dart';
import 'token_storage_service.dart';

/// Rule controlling which grades keep/increment the user's Grade Streak ("Széria").
enum StreakRuleMode {
  positiveImpact(
    key: 'positive_impact',
    label: 'Átlagjavító (pozitív hatás)',
    shortLabel: 'Átlagjavító',
    description: 'Minden jegy növeli a szériát, ami javítja a tárgyi átlagot vagy tartja az 5,0-t.',
  ),
  minGrade5(
    key: 'min_5',
    label: 'Csak 5-ös',
    shortLabel: 'Csak 5',
    description: 'Kizárólag a jeles (5) osztályzatok növelik a szériát.',
  ),
  minGrade4(
    key: 'min_4',
    label: '4-es vagy jobb (4+)',
    shortLabel: '4+',
    description: 'A 4-es és 5-ös jegyek növelik a szériát.',
  ),
  minGrade3(
    key: 'min_3',
    label: '3-as vagy jobb (3+)',
    shortLabel: '3+',
    description: 'A 3-as, 4-es és 5-ös jegyek növelik a szériát.',
  );

  final String key;
  final String label;
  final String shortLabel;
  final String description;

  const StreakRuleMode({
    required this.key,
    required this.label,
    required this.shortLabel,
    required this.description,
  });

  static StreakRuleMode fromKey(String? raw) {
    for (final m in values) {
      if (m.key == raw || m.name == raw) return m;
    }
    return StreakRuleMode.positiveImpact;
  }
}

/// Outcome of a single chronological grade in the streak timeline.
enum StreakStepOutcome {
  incremented,
  frozen,
  broken,
}

class StreakTimelineEntry {
  final Grade grade;
  final String gradeKey;
  final StreakStepOutcome outcome;
  final double? avgBefore;
  final double? avgAfter;
  final int streakAfter;
  final StreakRuleMode ruleApplied;

  const StreakTimelineEntry({
    required this.grade,
    required this.gradeKey,
    required this.outcome,
    required this.avgBefore,
    required this.avgAfter,
    required this.streakAfter,
    required this.ruleApplied,
  });
}

/// Persisted per-account Streak configuration & Szériamentő token state.
class GradeStreakConfig {
  final StreakRuleMode globalRule;
  final Map<String, StreakRuleMode> subjectRules;
  final Set<String> frozenGradeKeys;
  final Set<String> dismissedBreakGradeKeys;
  final int devBonusStreak;
  final int devBonusFreezes;
  final int maxStreak;
  final DateTime? resetBaselineAt;

  const GradeStreakConfig({
    this.globalRule = StreakRuleMode.positiveImpact,
    this.subjectRules = const <String, StreakRuleMode>{},
    this.frozenGradeKeys = const <String>{},
    this.dismissedBreakGradeKeys = const <String>{},
    this.devBonusStreak = 0,
    this.devBonusFreezes = 0,
    this.maxStreak = 0,
    this.resetBaselineAt,
  });

  StreakRuleMode ruleForSubject(String subjectUid, String subjectName) {
    final uidKey = subjectUid.trim();
    if (uidKey.isNotEmpty && subjectRules.containsKey(uidKey)) {
      return subjectRules[uidKey]!;
    }
    final nameKey = subjectName.trim().toLowerCase();
    if (nameKey.isNotEmpty && subjectRules.containsKey(nameKey)) {
      return subjectRules[nameKey]!;
    }
    return globalRule;
  }

  GradeStreakConfig copyWith({
    StreakRuleMode? globalRule,
    Map<String, StreakRuleMode>? subjectRules,
    Set<String>? frozenGradeKeys,
    Set<String>? dismissedBreakGradeKeys,
    int? devBonusStreak,
    int? devBonusFreezes,
    int? maxStreak,
    DateTime? resetBaselineAt,
    bool clearResetBaseline = false,
  }) {
    return GradeStreakConfig(
      globalRule: globalRule ?? this.globalRule,
      subjectRules: subjectRules ?? this.subjectRules,
      frozenGradeKeys: frozenGradeKeys ?? this.frozenGradeKeys,
      dismissedBreakGradeKeys:
          dismissedBreakGradeKeys ?? this.dismissedBreakGradeKeys,
      devBonusStreak: devBonusStreak ?? this.devBonusStreak,
      devBonusFreezes: devBonusFreezes ?? this.devBonusFreezes,
      maxStreak: maxStreak ?? this.maxStreak,
      resetBaselineAt:
          clearResetBaseline ? null : (resetBaselineAt ?? this.resetBaselineAt),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'globalRule': globalRule.key,
        'subjectRules': {
          for (final e in subjectRules.entries) e.key: e.value.key,
        },
        'frozenGradeKeys': frozenGradeKeys.toList(growable: false),
        'dismissedBreakGradeKeys':
            dismissedBreakGradeKeys.toList(growable: false),
        'devBonusStreak': devBonusStreak,
        'devBonusFreezes': devBonusFreezes,
        'maxStreak': maxStreak,
        if (resetBaselineAt != null)
          'resetBaselineAt': resetBaselineAt!.toUtc().toIso8601String(),
      };

  factory GradeStreakConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const GradeStreakConfig();
    final rawSubj = json['subjectRules'];
    final subjMap = <String, StreakRuleMode>{};
    if (rawSubj is Map) {
      rawSubj.forEach((k, v) {
        final key = k.toString().trim();
        if (key.isNotEmpty) {
          subjMap[key] = StreakRuleMode.fromKey(v?.toString());
        }
      });
    }
    Set<String> parseSet(Object? raw) {
      if (raw is! List) return const <String>{};
      return raw
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toSet();
    }

    return GradeStreakConfig(
      globalRule: StreakRuleMode.fromKey(json['globalRule']?.toString()),
      subjectRules: subjMap,
      frozenGradeKeys: parseSet(json['frozenGradeKeys']),
      dismissedBreakGradeKeys: parseSet(json['dismissedBreakGradeKeys']),
      devBonusStreak: (json['devBonusStreak'] as num?)?.toInt() ?? 0,
      devBonusFreezes: (json['devBonusFreezes'] as num?)?.toInt() ?? 0,
      maxStreak: (json['maxStreak'] as num?)?.toInt() ?? 0,
      resetBaselineAt: json['resetBaselineAt'] != null
          ? DateTime.tryParse(json['resetBaselineAt'].toString())
          : null,
    );
  }
}

/// Complete computed Streak & Szériamentő snapshot for UI rendering.
class GradeStreakSnapshot {
  final int currentStreak;
  final int bestStreak;
  final int availableFreezes;
  final int flawlessWeeksCount;
  final int consecutiveFlawlessWeeks;
  final int totalEarnedFreezes;
  final int usedFreezesCount;
  final GradeStreakConfig config;
  final List<StreakTimelineEntry> timeline;

  /// Non-null when the latest breaking grade broke a streak > 0 and can still
  /// be rescued by spending 1 `Szériamentő` token.
  final StreakTimelineEntry? restorableBreakEntry;
  final int streakBeforeRestorableBreak;

  const GradeStreakSnapshot({
    required this.currentStreak,
    required this.bestStreak,
    required this.availableFreezes,
    required this.flawlessWeeksCount,
    required this.consecutiveFlawlessWeeks,
    required this.totalEarnedFreezes,
    required this.usedFreezesCount,
    required this.config,
    required this.timeline,
    this.restorableBreakEntry,
    this.streakBeforeRestorableBreak = 0,
  });

  bool get canOfferFreezeRestore =>
      restorableBreakEntry != null &&
      streakBeforeRestorableBreak > 0 &&
      availableFreezes > 0;
}

/// Computes and persists Grade Streaks ("Széria") and Streak Freezes
/// ("Szériamentő" earned from flawless 0-absence, 0-lateness school weeks).
class GradeStreakService {
  GradeStreakService._();

  static final GradeStreakService instance = GradeStreakService._();

  static const String _prefsKeyPrefix = 'tinta_grade_streak_v1_';

  /// Bumped whenever rules, freeze tokens, or dev simulations change so UI
  /// pills and modals rebuild reactively.
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  final Map<String, GradeStreakConfig> _cache = <String, GradeStreakConfig>{};

  static String _prefsKeyFor(String accountKey) {
    final clean = accountKey.trim().isEmpty ? 'default' : accountKey.trim();
    return '$_prefsKeyPrefix$clean';
  }

  static String gradeKey(Grade g) {
    final uid = g.uid.trim();
    if (uid.isNotEmpty) return uid;
    return '${g.subject.uid}_${g.recordedAt.toUtc().toIso8601String()}_${g.numericValue ?? g.strValue}_${g.topic ?? ''}';
  }

  GradeStreakConfig getCachedConfig(String accountKey) =>
      _cache[_prefsKeyFor(accountKey)] ?? const GradeStreakConfig();

  Future<GradeStreakConfig> loadConfig(String accountKey) async {
    final key = _prefsKeyFor(accountKey);
    if (_cache.containsKey(key)) return _cache[key]!;
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(key);
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          final parsed = GradeStreakConfig.fromJson(decoded);
          _cache[key] = parsed;
          Future.microtask(() => revision.value++);
          return parsed;
        }
      }
    } catch (_) {}
    const empty = GradeStreakConfig();
    _cache[key] = empty;
    return empty;
  }

  Future<void> saveConfig(String accountKey, GradeStreakConfig config) async {
    final key = _prefsKeyFor(accountKey);
    _cache[key] = config;
    revision.value++;
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(key, jsonEncode(config.toJson()));
    } catch (_) {}
  }

  /// Automatically persists [recomputedMaxStreak] when the stored record is
  /// `0` or out of sync with the full chronological grade history.
  Future<void> syncMaxStreakIfNeeded(
    String accountKey,
    int recomputedMaxStreak,
  ) async {
    final current = await loadConfig(accountKey);
    if (recomputedMaxStreak > 0 && current.maxStreak != recomputedMaxStreak) {
      await saveConfig(
        accountKey,
        current.copyWith(maxStreak: recomputedMaxStreak),
      );
    }
  }

  /// Counts completed school weeks in the current school year with 0 absences
  /// and 0 late arrivals (`0 hiányzás, 0 késés`), returning both total flawless
  /// weeks and current consecutive flawless week run.
  static ({int totalFlawlessWeeks, int consecutiveFlawlessWeeks})
      computeFlawlessSchoolWeeks({
    required List<Omission> omissions,
    DateTime? nowOverride,
  }) {
    final now = DateUtils.dateOnly((nowOverride ?? DateTime.now()).toLocal());
    final startYear = SchoolYearScheduleService.resolveSchoolYearStart(now);
    final schedule =
        SchoolYearScheduleService.buildNationalHungarianSchedule(startYear);

    // First Monday on or after Sept 1 of the active school year.
    var cursor = DateTime(startYear, 9, 1);
    while (cursor.weekday != DateTime.monday) {
      cursor = DateTime(cursor.year, cursor.month, cursor.day + 1);
    }

    // Build set of local calendar days that had any absence or late arrival.
    final taintedDays = <DateTime>{};
    for (final o in omissions) {
      taintedDays.add(DateUtils.dateOnly(o.date.toLocal()));
    }

    int totalFlawless = 0;
    int currentRun = 0;

    // Only count COMPLETED school weeks (Monday..Friday where Friday < today).
    while (true) {
      final friday = DateTime(cursor.year, cursor.month, cursor.day + 4);
      if (!friday.isBefore(now)) break;

      // Skip weeks that fall entirely inside a school break (e.g. winter/autumn break).
      var hasSchoolDay = false;
      var hasOmission = false;
      for (int offset = 0; offset < 5; offset++) {
        final day = DateTime(cursor.year, cursor.month, cursor.day + offset);
        final isBreak = schedule.events.any(
          (ev) =>
              (ev.type == SchoolYearEventType.schoolBreak ||
                  ev.type == SchoolYearEventType.nationalHoliday) &&
              ev.isOngoingOn(day),
        );
        if (!isBreak) {
          hasSchoolDay = true;
        }
        if (taintedDays.contains(day)) {
          hasOmission = true;
        }
      }

      if (hasSchoolDay) {
        if (!hasOmission) {
          totalFlawless++;
          currentRun++;
        } else {
          currentRun = 0;
        }
      }
      cursor = DateTime(cursor.year, cursor.month, cursor.day + 7);
    }

    return (
      totalFlawlessWeeks: totalFlawless,
      consecutiveFlawlessWeeks: currentRun,
    );
  }

  /// Pure computation evaluating the full Grade Streak & Szériamentő state.
  static GradeStreakSnapshot evaluate({
    required List<Grade> allGrades,
    required List<Omission> omissions,
    required GradeStreakConfig config,
    UserProfilePrefs? prefs,
    DateTime? nowOverride,
  }) {
    final allow200 = prefs?.calcAllow200Weight ?? true;
    final flawless = computeFlawlessSchoolWeeks(
      omissions: omissions,
      nowOverride: nowOverride,
    );

    final numericGrades = allGrades
        .where((g) => g.numericValue != null && g.numericValue! >= 1 && g.numericValue! <= 5)
        .toList()
      ..sort((a, b) {
        final c1 = a.recordedAt.compareTo(b.recordedAt);
        if (c1 != 0) return c1;
        final c2 = a.recordDate.compareTo(b.recordDate);
        if (c2 != 0) return c2;
        return a.uid.compareTo(b.uid);
      });

    final weightedSums = <String, double>{};
    final totalWeights = <String, double>{};

    int streak = 0;
    int best = 0;
    int fullHistoryStreak = 0;
    int fullHistoryBest = 0;
    int usedFreezes = 0;
    final timeline = <StreakTimelineEntry>[];
    StreakTimelineEntry? lastUnfrozenBreak;
    int streakBeforeLastBreak = 0;

    for (final g in numericGrades) {
      final subjKey = g.subject.uid.trim().isNotEmpty
          ? g.subject.uid.trim()
          : g.subject.name.trim().toLowerCase();
      final rawW = (g.weightPercentage ?? 100).toDouble();
      final weight = rawW <= 0
          ? 100.0
          : (!allow200 && rawW > 100.0 ? 100.0 : rawW);
      final value = g.numericValue!.toDouble();

      final prevSum = weightedSums[subjKey] ?? 0.0;
      final prevWeight = totalWeights[subjKey] ?? 0.0;
      final double? avgBefore = prevWeight > 0 ? prevSum / prevWeight : null;

      final nextSum = prevSum + value * weight;
      final nextWeight = prevWeight + weight;
      final avgAfter = nextSum / nextWeight;

      weightedSums[subjKey] = nextSum;
      totalWeights[subjKey] = nextWeight;

      final rule = config.ruleForSubject(g.subject.uid, g.subject.name);
      final bool isPositive;
      switch (rule) {
        case StreakRuleMode.positiveImpact:
          if (avgBefore == null) {
            isPositive = g.numericValue! >= 4;
          } else {
            final raisesAverage = avgAfter > avgBefore + 1e-6;
            final keepsPerfectFive =
                avgBefore >= 4.999 && g.numericValue == 5;
            isPositive = raisesAverage || keepsPerfectFive;
          }
          break;
        case StreakRuleMode.minGrade5:
          isPositive = g.numericValue! >= 5;
          break;
        case StreakRuleMode.minGrade4:
          isPositive = g.numericValue! >= 4;
          break;
        case StreakRuleMode.minGrade3:
          isPositive = g.numericValue! >= 3;
          break;
      }

      final gKey = gradeKey(g);
      if (isPositive) {
        fullHistoryStreak++;
        if (fullHistoryStreak > fullHistoryBest) {
          fullHistoryBest = fullHistoryStreak;
        }
      } else if (!config.frozenGradeKeys.contains(gKey)) {
        fullHistoryStreak = 0;
      }

      // Respect Developer Options "Reset Streak" baseline for active streak
      // counting while preserving full chronological history for Rekord.
      if (config.resetBaselineAt != null &&
          !g.recordedAt.isAfter(config.resetBaselineAt!)) {
        continue;
      }

      StreakStepOutcome outcome;
      if (isPositive) {
        streak++;
        if (streak > best) best = streak;
        outcome = StreakStepOutcome.incremented;
        lastUnfrozenBreak = null;
        streakBeforeLastBreak = 0;
      } else if (config.frozenGradeKeys.contains(gKey)) {
        usedFreezes++;
        outcome = StreakStepOutcome.frozen;
        lastUnfrozenBreak = null;
        streakBeforeLastBreak = 0;
      } else {
        final prevStreak = streak;
        streak = 0;
        outcome = StreakStepOutcome.broken;
        if (prevStreak > 0 && !config.dismissedBreakGradeKeys.contains(gKey)) {
          streakBeforeLastBreak = prevStreak;
          lastUnfrozenBreak = StreakTimelineEntry(
            grade: g,
            gradeKey: gKey,
            outcome: outcome,
            avgBefore: avgBefore,
            avgAfter: avgAfter,
            streakAfter: 0,
            ruleApplied: rule,
          );
        } else {
          lastUnfrozenBreak = null;
          streakBeforeLastBreak = 0;
        }
      }

      timeline.add(
        StreakTimelineEntry(
          grade: g,
          gradeKey: gKey,
          outcome: outcome,
          avgBefore: avgBefore,
          avgAfter: avgAfter,
          streakAfter: streak,
          ruleApplied: rule,
        ),
      );
    }

    final effectiveCurrent = math.max(0, streak + config.devBonusStreak);
    final historicalBest = math.max(fullHistoryBest, best);
    final effectiveBest = math.max(historicalBest, effectiveCurrent);
    final totalEarned =
        math.max(0, flawless.totalFlawlessWeeks + config.devBonusFreezes);
    final availableFreezes = math.max(0, totalEarned - usedFreezes);

    return GradeStreakSnapshot(
      currentStreak: effectiveCurrent,
      bestStreak: effectiveBest,
      availableFreezes: availableFreezes,
      flawlessWeeksCount: flawless.totalFlawlessWeeks,
      consecutiveFlawlessWeeks: flawless.consecutiveFlawlessWeeks,
      totalEarnedFreezes: totalEarned,
      usedFreezesCount: usedFreezes,
      config: config,
      timeline: timeline,
      restorableBreakEntry: lastUnfrozenBreak,
      streakBeforeRestorableBreak: streakBeforeLastBreak,
    );
  }

  /// Strictly calculates the longest consecutive streak achieved within the
  /// `[windowStart, windowEnd]` calendar month window (using full chronological
  /// subject averages up to [windowEnd] so `positiveImpact` has accurate
  /// `avgBefore`, while resetting the streak counter at [windowStart]).
  static int computeMonthlyPeakStreak({
    required List<Grade> allGrades,
    required DateTime windowStart,
    required DateTime windowEnd,
    required GradeStreakConfig config,
    UserProfilePrefs? prefs,
  }) {
    final allow200 = prefs?.calcAllow200Weight ?? true;
    final numericGrades = allGrades
        .where((g) => g.numericValue != null && g.numericValue! >= 1 && g.numericValue! <= 5)
        .toList()
      ..sort((a, b) {
        final c1 = a.recordedAt.compareTo(b.recordedAt);
        if (c1 != 0) return c1;
        final c2 = a.recordDate.compareTo(b.recordDate);
        if (c2 != 0) return c2;
        return a.uid.compareTo(b.uid);
      });

    final weightedSums = <String, double>{};
    final totalWeights = <String, double>{};
    int monthStreak = 0;
    int monthBest = 0;

    for (final g in numericGrades) {
      final localDt = g.recordedAt.toLocal();
      if (localDt.isAfter(windowEnd)) break;

      final subjKey = g.subject.uid.trim().isNotEmpty
          ? g.subject.uid.trim()
          : g.subject.name.trim().toLowerCase();
      final rawW = (g.weightPercentage ?? 100).toDouble();
      final weight = rawW <= 0
          ? 100.0
          : (!allow200 && rawW > 100.0 ? 100.0 : rawW);
      final value = g.numericValue!.toDouble();

      final prevSum = weightedSums[subjKey] ?? 0.0;
      final prevWeight = totalWeights[subjKey] ?? 0.0;
      final double? avgBefore = prevWeight > 0 ? prevSum / prevWeight : null;

      final nextSum = prevSum + value * weight;
      final nextWeight = prevWeight + weight;
      final avgAfter = nextSum / nextWeight;

      weightedSums[subjKey] = nextSum;
      totalWeights[subjKey] = nextWeight;

      if (localDt.isBefore(windowStart)) {
        continue;
      }

      final rule = config.ruleForSubject(g.subject.uid, g.subject.name);
      final bool isPositive;
      switch (rule) {
        case StreakRuleMode.positiveImpact:
          if (avgBefore == null) {
            isPositive = g.numericValue! >= 4;
          } else {
            final raisesAverage = avgAfter > avgBefore + 1e-6;
            final keepsPerfectFive =
                avgBefore >= 4.999 && g.numericValue == 5;
            isPositive = raisesAverage || keepsPerfectFive;
          }
          break;
        case StreakRuleMode.minGrade5:
          isPositive = g.numericValue! >= 5;
          break;
        case StreakRuleMode.minGrade4:
          isPositive = g.numericValue! >= 4;
          break;
        case StreakRuleMode.minGrade3:
          isPositive = g.numericValue! >= 3;
          break;
      }

      final gKey = gradeKey(g);
      if (isPositive) {
        monthStreak++;
        if (monthStreak > monthBest) {
          monthBest = monthStreak;
        }
      } else if (!config.frozenGradeKeys.contains(gKey)) {
        monthStreak = 0;
      }
    }

    return monthBest;
  }

  /// Applies a `Szériamentő` token to [gradeKey] so the breaking grade no
  /// longer resets the streak.
  Future<GradeStreakConfig> applyFreezeToGrade(
    String accountKey,
    String targetGradeKey,
  ) async {
    final current = await loadConfig(accountKey);
    final nextFrozen = Set<String>.from(current.frozenGradeKeys)
      ..add(targetGradeKey);
    final nextDismissed = Set<String>.from(current.dismissedBreakGradeKeys)
      ..remove(targetGradeKey);
    final updated = current.copyWith(
      frozenGradeKeys: nextFrozen,
      dismissedBreakGradeKeys: nextDismissed,
    );
    await saveConfig(accountKey, updated);
    return updated;
  }

  /// Dismisses the restore prompt for a breaking grade without spending a token.
  Future<GradeStreakConfig> dismissRestorableBreak(
    String accountKey,
    String targetGradeKey,
  ) async {
    final current = await loadConfig(accountKey);
    final nextDismissed = Set<String>.from(current.dismissedBreakGradeKeys)
      ..add(targetGradeKey);
    final updated = current.copyWith(dismissedBreakGradeKeys: nextDismissed);
    await saveConfig(accountKey, updated);
    return updated;
  }

  /// Updates the global streak rule.
  Future<GradeStreakConfig> setGlobalRule(
    String accountKey,
    StreakRuleMode mode,
  ) async {
    final current = await loadConfig(accountKey);
    final updated = current.copyWith(globalRule: mode);
    await saveConfig(accountKey, updated);
    return updated;
  }

  /// Sets or clears (`mode == null`) a per-subject streak rule override.
  Future<GradeStreakConfig> setSubjectRule(
    String accountKey,
    String subjectKey,
    StreakRuleMode? mode,
  ) async {
    final current = await loadConfig(accountKey);
    final nextMap = Map<String, StreakRuleMode>.from(current.subjectRules);
    if (mode == null) {
      nextMap.remove(subjectKey);
    } else {
      nextMap[subjectKey] = mode;
    }
    final updated = current.copyWith(subjectRules: nextMap);
    await saveConfig(accountKey, updated);
    return updated;
  }

  // --- Developer Options Test Controls ---

  Future<GradeStreakConfig> devIncrementStreak(String accountKey) async {
    final current = await loadConfig(accountKey);
    final updated = current.copyWith(
      devBonusStreak: current.devBonusStreak + 1,
    );
    await saveConfig(accountKey, updated);
    return updated;
  }

  Future<GradeStreakConfig> devGrantFreezeToken(String accountKey) async {
    final current = await loadConfig(accountKey);
    final updated = current.copyWith(
      devBonusFreezes: current.devBonusFreezes + 1,
    );
    await saveConfig(accountKey, updated);
    return updated;
  }

  Future<GradeStreakConfig> devConsumeSimulatedFreeze(String accountKey) async {
    final current = await loadConfig(accountKey);
    final updated = current.copyWith(
      devBonusFreezes: current.devBonusFreezes - 1,
    );
    await saveConfig(accountKey, updated);
    return updated;
  }

  Future<GradeStreakConfig> devResetStreak(String accountKey) async {
    final current = await loadConfig(accountKey);
    final updated = current.copyWith(
      devBonusStreak: 0,
      frozenGradeKeys: const <String>{},
      dismissedBreakGradeKeys: const <String>{},
      resetBaselineAt: DateTime.now().toUtc(),
    );
    await saveConfig(accountKey, updated);
    return updated;
  }
}
