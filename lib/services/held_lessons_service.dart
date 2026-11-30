import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'demo_data_service.dart';
import 'kreta_client.dart';
import 'school_year_schedule_service.dart';
import 'subject_lesson_counter.dart';
import 'token_storage_service.dart';
import '../widgets/period_countdown_badge.dart'
    show isInactivePlaceholderLesson, isLessonCancelled;

const String kHeldLessonsWeekCachePrefix = 'held_lessons_weeks_v1_';

/// Per-week summarized counts of actual non-cancelled held lessons.
class HeldLessonsWeekSummary {
  final String weekStartIso;
  final Map<String, int> byUid;
  final Map<String, int> byName;
  final Map<int, Map<String, int>> byWeekdayUid;
  final Map<int, Map<String, int>> byWeekdayName;

  const HeldLessonsWeekSummary({
    required this.weekStartIso,
    required this.byUid,
    required this.byName,
    required this.byWeekdayUid,
    required this.byWeekdayName,
  });

  bool get isEmpty => byUid.isEmpty && byName.isEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'weekStartIso': weekStartIso,
        'byUid': byUid,
        'byName': byName,
        'byWeekdayUid': byWeekdayUid.map((k, v) => MapEntry('$k', v)),
        'byWeekdayName': byWeekdayName.map((k, v) => MapEntry('$k', v)),
      };

  static Map<String, int> _parseIntMap(Object? raw) {
    if (raw is! Map) return const <String, int>{};
    final out = <String, int>{};
    raw.forEach((k, v) {
      final key = k.toString().trim();
      final val = v is num ? v.toInt() : int.tryParse(v.toString());
      if (key.isNotEmpty && val != null && val > 0) {
        out[key] = val;
      }
    });
    return out;
  }

  static Map<int, Map<String, int>> _parseWeekdayMap(Object? raw) {
    if (raw is! Map) return const <int, Map<String, int>>{};
    final out = <int, Map<String, int>>{};
    raw.forEach((k, v) {
      final day = int.tryParse(k.toString());
      if (day != null && day >= 1 && day <= 7) {
        final parsed = _parseIntMap(v);
        if (parsed.isNotEmpty) {
          out[day] = parsed;
        }
      }
    });
    return out;
  }

  factory HeldLessonsWeekSummary.fromJson(
    String weekStartIso,
    Map<String, dynamic> json,
  ) {
    return HeldLessonsWeekSummary(
      weekStartIso: weekStartIso,
      byUid: _parseIntMap(json['byUid']),
      byName: _parseIntMap(json['byName']),
      byWeekdayUid: _parseWeekdayMap(json['byWeekdayUid']),
      byWeekdayName: _parseWeekdayMap(json['byWeekdayName']),
    );
  }
}

/// Aggregated actual held lesson counts from the start of the academic year up
/// to `DateTime.now()`, indexed both by `Tantargy.Uid` and normalized
/// `Tantargy.Nev`.
class HeldLessonsResult {
  final DateTime academicYearStart;
  final DateTime computedAt;
  final Map<String, int> bySubjectUid;
  final Map<String, int> byNormalizedSubjectName;
  final int fetchedWeeksCount;
  final int estimatedWeeksCount;

  const HeldLessonsResult({
    required this.academicYearStart,
    required this.computedAt,
    required this.bySubjectUid,
    required this.byNormalizedSubjectName,
    required this.fetchedWeeksCount,
    required this.estimatedWeeksCount,
  });

  bool get isEmpty =>
      bySubjectUid.isEmpty && byNormalizedSubjectName.isEmpty;

  /// Looks up the exact held lesson count for a subject, preferring strict
  /// `Tantargy.Uid` match and falling back to normalized `Tantargy.Nev`.
  int? countFor({
    String? subjectUid,
    String? rawSubjectName,
    String? resolvedSubjectName,
  }) {
    final cleanUid = subjectUid?.trim() ?? '';
    if (cleanUid.isNotEmpty) {
      final byUidVal =
          bySubjectUid[cleanUid] ?? bySubjectUid[cleanUid.toLowerCase()];
      if (byUidVal != null && byUidVal > 0) return byUidVal;
    }
    final normRaw = HeldLessonsService.normalizeSubjectName(rawSubjectName);
    if (normRaw.isNotEmpty) {
      final byRawVal = byNormalizedSubjectName[normRaw];
      if (byRawVal != null && byRawVal > 0) return byRawVal;
    }
    final normResolved =
        HeldLessonsService.normalizeSubjectName(resolvedSubjectName);
    if (normResolved.isNotEmpty) {
      final byResVal = byNormalizedSubjectName[normResolved];
      if (byResVal != null && byResVal > 0) return byResVal;
    }
    return null;
  }
}

/// Fetches, locally caches, and aggregates actual historical KRÉTA timetable
/// weeks from the first school day of the current academic year up to `now`
/// so the `"Hiányzások"` tab uses true non-cancelled held lesson counts instead
/// of fragile `singleWeek * elapsedWeeks` approximations.
///
/// - Completed past weeks (`weekSunday < today`) are persisted in
///   [SharedPreferences] per account & school year so they are fetched once.
/// - The current week is always refreshed live so today's lessons with
///   `start <= now` are exact.
/// - Absences (`igazolt`, `igazolandó`, `igazolatlan`) are NEVER subtracted.
/// - Only weeks that fail to fetch fall back to A/B-week parity + holiday-aware
///   estimation.
class HeldLessonsService {
  static final HeldLessonsService instance = HeldLessonsService();

  final Future<SharedPreferences> Function() _prefsProvider;

  HeldLessonsService({
    Future<SharedPreferences> Function()? prefsProvider,
  }) : _prefsProvider = prefsProvider ?? SharedPreferences.getInstance;

  static String normalizeSubjectName(String? raw) {
    if (raw == null) return '';
    return raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  }

  static String _formatDateIso(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  static DateTime _mondayOf(DateTime date) {
    final d = DateUtils.dateOnly(date);
    return d.subtract(Duration(days: d.weekday - DateTime.monday));
  }

  /// Resolves the first school day of the current academic year from
  /// [schedule] (`Tanév rendje` "Első tanítási nap"), falling back to
  /// [KretaClient.getFirstSchoolDay].
  static DateTime resolveAcademicYearStart(
    DateTime now, {
    SchoolYearSchedule? schedule,
  }) {
    final localNow = now.toLocal();
    final fallback = DateUtils.dateOnly(KretaClient.getFirstSchoolDay(localNow));
    if (schedule == null || schedule.events.isEmpty) {
      return fallback;
    }

    DateTime? matchedStart;
    for (final event in schedule.events) {
      final lower = event.title.trim().toLowerCase();
      final isFirstDay = lower.contains('első tanítási') ||
          lower.contains('elso tanitasi') ||
          lower.contains('tanév első');
      if (!isFirstDay) continue;
      final candidate = DateUtils.dateOnly(event.startDate.toLocal());
      // Sanity check: must belong to the current academic year window (Aug-Oct).
      if (candidate.year == fallback.year &&
          candidate.month >= 8 &&
          candidate.month <= 10) {
        matchedStart = candidate;
        break;
      }
    }
    return matchedStart ?? fallback;
  }

  /// Enumerates all `(weekMonday, weekSunday, weekIndex)` tuples from the week
  /// containing [academicStart] through the week containing [now].
  static List<({DateTime monday, DateTime sunday, int weekIndex})>
      enumerateAcademicWeeks(DateTime academicStart, DateTime now) {
    final startDay = DateUtils.dateOnly(academicStart.toLocal());
    final today = DateUtils.dateOnly(now.toLocal());
    if (today.isBefore(startDay)) {
      return const [];
    }
    final firstMonday = _mondayOf(startDay);
    final lastMonday = _mondayOf(today);
    final weeks = <({DateTime monday, DateTime sunday, int weekIndex})>[];
    var cursor = firstMonday;
    var index = 0;
    while (!cursor.isAfter(lastMonday)) {
      final sunday = cursor.add(const Duration(days: 6));
      weeks.add((monday: cursor, sunday: sunday, weekIndex: index));
      cursor = cursor.add(const Duration(days: 7));
      index++;
    }
    return weeks;
  }

  /// Returns `true` when [lesson] is a genuine, non-cancelled, non-placeholder
  /// lesson whose end time is `<= now`, on or after [academicStart], and on a
  /// teaching day according to [schedule] (when supplied).
  static bool isCountableHeldLesson(
    Lesson lesson, {
    required DateTime academicStart,
    required DateTime now,
    SchoolYearSchedule? schedule,
  }) {
    return SubjectLessonCounter.isLessonActuallyHeld(
      lesson,
      firstSchoolDay: academicStart,
      now: now,
      schedule: schedule,
      enforceCalendarSchoolDay: schedule != null,
    );
  }

  static String _lessonDedupeKey(Lesson lesson) =>
      SubjectLessonCounter.deduplicationKey(lesson);

  /// Counts actual non-cancelled, deduplicated lessons in [lessons] with
  /// `end <= now` grouped strictly by `Tantargy.Uid` (lowercased) and
  /// normalized `Tantargy.Nev`. NEVER subtracts absences.
  static HeldLessonsWeekSummary summarizeWeekLessons({
    required DateTime weekMonday,
    required List<Lesson> lessons,
    required DateTime academicStart,
    required DateTime now,
    SchoolYearSchedule? schedule,
  }) {
    final weekStart = DateUtils.dateOnly(weekMonday);
    final weekEnd = weekStart.add(const Duration(days: 6));
    final byUid = <String, int>{};
    final byName = <String, int>{};
    final byWeekdayUid = <int, Map<String, int>>{};
    final byWeekdayName = <int, Map<String, int>>{};
    final seenKeys = <String>{};

    for (final lesson in lessons) {
      if (!isCountableHeldLesson(
        lesson,
        academicStart: academicStart,
        now: now,
        schedule: schedule,
      )) {
        continue;
      }
      final startLocal = lesson.start.toLocal();
      final day = DateUtils.dateOnly(startLocal);
      if (day.isBefore(weekStart) || day.isAfter(weekEnd)) continue;
      if (!seenKeys.add(_lessonDedupeKey(lesson))) continue;

      final weekday = startLocal.weekday;
      final uid = lesson.subject?.uid.trim().toLowerCase() ?? '';
      if (uid.isNotEmpty) {
        byUid[uid] = (byUid[uid] ?? 0) + 1;
        final dayMap = byWeekdayUid.putIfAbsent(weekday, () => <String, int>{});
        dayMap[uid] = (dayMap[uid] ?? 0) + 1;
      }

      final rawName = lesson.subject?.name ?? lesson.name;
      final normName = normalizeSubjectName(rawName);
      if (normName.isNotEmpty) {
        byName[normName] = (byName[normName] ?? 0) + 1;
        final dayMap =
            byWeekdayName.putIfAbsent(weekday, () => <String, int>{});
        dayMap[normName] = (dayMap[normName] ?? 0) + 1;
      }
    }

    return HeldLessonsWeekSummary(
      weekStartIso: _formatDateIso(weekStart),
      byUid: byUid,
      byName: byName,
      byWeekdayUid: byWeekdayUid,
      byWeekdayName: byWeekdayName,
    );
  }

  /// Determines whether [day] is a school day according to [schedule]
  /// (excluding school breaks, national holidays, and tanítás nélküli napok,
  /// while honoring working Saturdays).
  static bool isSchoolDay(DateTime day, {SchoolYearSchedule? schedule}) {
    final d = DateUtils.dateOnly(day.toLocal());
    if (schedule != null) {
      for (final event in schedule.events) {
        if (!event.isOngoingOn(d)) continue;
        if (event.type == SchoolYearEventType.workingSaturday) {
          return true;
        }
        if (event.type == SchoolYearEventType.schoolBreak ||
            event.type == SchoolYearEventType.nationalHoliday ||
            event.category == SchoolYearEventCategory.szunetek ||
            event.category == SchoolYearEventCategory.tanitasNelkuliNapok) {
          return false;
        }
      }
    }
    return d.weekday >= DateTime.monday && d.weekday <= DateTime.friday;
  }

  static String _cachePrefsKey(StoredSession session, DateTime academicStart) {
    final accountKey = TokenStorageService.accountKeyForSession(session);
    return '$kHeldLessonsWeekCachePrefix${accountKey}_${academicStart.year}';
  }

  /// Clears all persisted completed-week held-lesson caches for [session].
  Future<void> clearCacheForSession(StoredSession session) async {
    try {
      final sp = await _prefsProvider();
      final accountKey = TokenStorageService.accountKeyForSession(session);
      final prefix = '$kHeldLessonsWeekCachePrefix${accountKey}_';
      final keys = sp.getKeys().where((k) => k.startsWith(prefix)).toList();
      for (final k in keys) {
        await sp.remove(k);
      }
    } catch (_) {}
  }

  Future<Map<String, HeldLessonsWeekSummary>> _loadCachedWeeks(
    StoredSession session,
    DateTime academicStart,
  ) async {
    try {
      final sp = await _prefsProvider();
      final raw = sp.getString(_cachePrefsKey(session, academicStart));
      if (raw == null || raw.isEmpty) return <String, HeldLessonsWeekSummary>{};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return <String, HeldLessonsWeekSummary>{};
      final weeksRaw = decoded['weeks'];
      if (weeksRaw is! Map) return <String, HeldLessonsWeekSummary>{};
      final out = <String, HeldLessonsWeekSummary>{};
      weeksRaw.forEach((k, v) {
        final key = k.toString().trim();
        if (key.isNotEmpty && v is Map) {
          out[key] = HeldLessonsWeekSummary.fromJson(
            key,
            Map<String, dynamic>.from(v),
          );
        }
      });
      return out;
    } catch (_) {
      return <String, HeldLessonsWeekSummary>{};
    }
  }

  Future<void> _saveCachedWeeks(
    StoredSession session,
    DateTime academicStart,
    Map<String, HeldLessonsWeekSummary> completedWeeks,
  ) async {
    try {
      final sp = await _prefsProvider();
      final payload = <String, dynamic>{
        'version': 1,
        'academicYearStart': _formatDateIso(academicStart),
        'weeks': completedWeeks.map((k, v) => MapEntry(k, v.toJson())),
      };
      await sp.setString(
        _cachePrefsKey(session, academicStart),
        jsonEncode(payload),
      );
    } catch (_) {}
  }

  static HeldLessonsResult _aggregateWeeks({
    required DateTime academicStart,
    required DateTime now,
    required List<({DateTime monday, DateTime sunday, int weekIndex})> allWeeks,
    required Map<String, HeldLessonsWeekSummary> knownWeeks,
    required Set<String> failedWeekIsos,
    SchoolYearSchedule? schedule,
    List<Lesson>? fallbackReferenceLessons,
  }) {
    final totalByUid = <String, int>{};
    final totalByName = <String, int>{};
    var fetchedCount = 0;
    var estimatedCount = 0;

    // Collect parity-aware weekday profiles from successfully fetched weeks
    // (0 = A-week parity, 1 = B-week parity) for holiday/A-B-week fallback.
    final parityUidTotals = <int, Map<int, Map<String, double>>>{};
    final parityNameTotals = <int, Map<int, Map<String, double>>>{};
    final paritySampleCounts = <int, Map<int, int>>{};
    final allUidTotals = <int, Map<String, double>>{};
    final allNameTotals = <int, Map<String, double>>{};
    final allSampleCounts = <int, int>{};

    void recordProfile(int parity, HeldLessonsWeekSummary summary) {
      if (summary.isEmpty) return;
      final pSamples = paritySampleCounts.putIfAbsent(parity, () => <int, int>{});
      final pUids =
          parityUidTotals.putIfAbsent(parity, () => <int, Map<String, double>>{});
      final pNames =
          parityNameTotals.putIfAbsent(parity, () => <int, Map<String, double>>{});

      final observedWeekdays = <int>{
        ...summary.byWeekdayUid.keys,
        ...summary.byWeekdayName.keys,
      };
      for (final wd in observedWeekdays) {
        pSamples[wd] = (pSamples[wd] ?? 0) + 1;
        allSampleCounts[wd] = (allSampleCounts[wd] ?? 0) + 1;

        final uidDay = summary.byWeekdayUid[wd];
        if (uidDay != null) {
          final pDay = pUids.putIfAbsent(wd, () => <String, double>{});
          final aDay = allUidTotals.putIfAbsent(wd, () => <String, double>{});
          uidDay.forEach((uid, c) {
            pDay[uid] = (pDay[uid] ?? 0.0) + c;
            aDay[uid] = (aDay[uid] ?? 0.0) + c;
          });
        }
        final nameDay = summary.byWeekdayName[wd];
        if (nameDay != null) {
          final pDay = pNames.putIfAbsent(wd, () => <String, double>{});
          final aDay = allNameTotals.putIfAbsent(wd, () => <String, double>{});
          nameDay.forEach((name, c) {
            pDay[name] = (pDay[name] ?? 0.0) + c;
            aDay[name] = (aDay[name] ?? 0.0) + c;
          });
        }
      }
    }

    for (final w in allWeeks) {
      final iso = _formatDateIso(w.monday);
      final summary = knownWeeks[iso];
      if (summary != null) {
        fetchedCount++;
        summary.byUid.forEach((uid, c) {
          totalByUid[uid] = (totalByUid[uid] ?? 0) + c;
        });
        summary.byName.forEach((name, c) {
          totalByName[name] = (totalByName[name] ?? 0) + c;
        });
        recordProfile(w.weekIndex % 2, summary);
      }
    }

    // If zero historical weeks fetched (e.g. completely offline), seed fallback
    // profile from any in-memory reference lessons.
    if (allSampleCounts.isEmpty &&
        fallbackReferenceLessons != null &&
        fallbackReferenceLessons.isNotEmpty) {
      final refByWeek = <DateTime, List<Lesson>>{};
      for (final l in fallbackReferenceLessons) {
        if (isInactivePlaceholderLesson(l) || isLessonCancelled(l)) continue;
        final monday = _mondayOf(l.start.toLocal());
        refByWeek.putIfAbsent(monday, () => <Lesson>[]).add(l);
      }
      for (final entry in refByWeek.entries) {
        final summary = summarizeWeekLessons(
          weekMonday: entry.key,
          lessons: entry.value,
          academicStart: DateTime(2000, 1, 1),
          now: DateTime(2100, 1, 1),
        );
        recordProfile(0, summary);
        recordProfile(1, summary);
      }
    }

    // Estimate ONLY weeks that explicitly failed to fetch using A/B-week
    // parity + Tanév rendje holiday/break awareness.
    final today = DateUtils.dateOnly(now.toLocal());
    final startDay = DateUtils.dateOnly(academicStart.toLocal());
    for (final w in allWeeks) {
      final iso = _formatDateIso(w.monday);
      if (knownWeeks.containsKey(iso) || !failedWeekIsos.contains(iso)) {
        continue;
      }
      estimatedCount++;
      final parity = w.weekIndex % 2;
      final estUidFloat = <String, double>{};
      final estNameFloat = <String, double>{};

      var day = w.monday.isBefore(startDay) ? startDay : w.monday;
      final endLimit = w.sunday.isAfter(today) ? today : w.sunday;
      while (!day.isAfter(endLimit)) {
        if (isSchoolDay(day, schedule: schedule)) {
          // For working Saturdays, approximate using a standard school weekday
          // (Monday or Friday) if no Saturday profile exists.
          final lookupWd = (day.weekday == DateTime.saturday &&
                  (allSampleCounts[DateTime.saturday] ?? 0) == 0)
              ? DateTime.friday
              : day.weekday;

          final pCount = paritySampleCounts[parity]?[lookupWd] ?? 0;
          final aCount = allSampleCounts[lookupWd] ?? 0;

          final pUidByDay = parityUidTotals[parity];
          final uidMap = pCount > 0
              ? (pUidByDay == null ? null : pUidByDay[lookupWd])
              : allUidTotals[lookupWd];
          final denomUid = pCount > 0 ? pCount : aCount;
          if (uidMap != null && denomUid > 0) {
            uidMap.forEach((uid, sum) {
              estUidFloat[uid] = (estUidFloat[uid] ?? 0.0) + (sum / denomUid);
            });
          }

          final pNameByDay = parityNameTotals[parity];
          final nameMap = pCount > 0
              ? (pNameByDay == null ? null : pNameByDay[lookupWd])
              : allNameTotals[lookupWd];
          final denomName = pCount > 0 ? pCount : aCount;
          if (nameMap != null && denomName > 0) {
            nameMap.forEach((name, sum) {
              estNameFloat[name] =
                  (estNameFloat[name] ?? 0.0) + (sum / denomName);
            });
          }
        }
        day = day.add(const Duration(days: 1));
      }

      estUidFloat.forEach((uid, val) {
        final rounded = val.round();
        if (rounded > 0) {
          totalByUid[uid] = (totalByUid[uid] ?? 0) + rounded;
        }
      });
      estNameFloat.forEach((name, val) {
        final rounded = val.round();
        if (rounded > 0) {
          totalByName[name] = (totalByName[name] ?? 0) + rounded;
        }
      });
    }

    return HeldLessonsResult(
      academicYearStart: academicStart,
      computedAt: now,
      bySubjectUid: Map<String, int>.unmodifiable(totalByUid),
      byNormalizedSubjectName: Map<String, int>.unmodifiable(totalByName),
      fetchedWeeksCount: fetchedCount,
      estimatedWeeksCount: estimatedCount,
    );
  }

  /// Fetches and caches all historical KRÉTA timetable weeks from the first
  /// school day of the current academic year up to [nowOverride] (default
  /// `DateTime.now()`).
  ///
  /// Completed past weeks are loaded from local storage and only fetched once;
  /// the current week is always refreshed live.
  Future<HeldLessonsResult> computeHeldLessons({
    required StoredSession session,
    required Future<List<Lesson>> Function(DateTime from, DateTime to)
        fetchWeekLessons,
    SchoolYearSchedule? schedule,
    List<Lesson>? inMemoryLessons,
    DateTime? nowOverride,
    void Function(HeldLessonsResult partial)? onUpdate,
    int maxConcurrentFetches = 3,
  }) async {
    final now = (nowOverride ?? DateTime.now()).toLocal();
    final today = DateUtils.dateOnly(now);
    final academicStart = resolveAcademicYearStart(now, schedule: schedule);
    final allWeeks = enumerateAcademicWeeks(academicStart, now);

    if (allWeeks.isEmpty) {
      return HeldLessonsResult(
        academicYearStart: academicStart,
        computedAt: now,
        bySubjectUid: const <String, int>{},
        byNormalizedSubjectName: const <String, int>{},
        fetchedWeeksCount: 0,
        estimatedWeeksCount: 0,
      );
    }

    // Demo sessions never persist into real caches or hit live KRÉTA servers.
    final isDemo = DemoDataService.isDemoSession(session);
    final cachedCompleted = isDemo
        ? <String, HeldLessonsWeekSummary>{}
        : await _loadCachedWeeks(session, academicStart);

    final knownWeeks = <String, HeldLessonsWeekSummary>{};
    final weeksToFetch =
        <({DateTime monday, DateTime sunday, int weekIndex, bool isCompleted})>[];

    for (final w in allWeeks) {
      final iso = _formatDateIso(w.monday);
      final isCompleted = w.sunday.isBefore(today);
      if (isCompleted && cachedCompleted.containsKey(iso)) {
        knownWeeks[iso] = cachedCompleted[iso]!;
      } else {
        weeksToFetch.add((
          monday: w.monday,
          sunday: w.sunday,
          weekIndex: w.weekIndex,
          isCompleted: isCompleted,
        ));
      }
    }

    // Emit immediate snapshot combining cached completed weeks + exact
    // calendar-day A/B-parity estimates for pending weeks so UI denominators
    // never jump up from partial totals while background batches fetch.
    if (knownWeeks.isNotEmpty && onUpdate != null && weeksToFetch.isNotEmpty) {
      final pendingIsos =
          weeksToFetch.map((w) => _formatDateIso(w.monday)).toSet();
      onUpdate(
        _aggregateWeeks(
          academicStart: academicStart,
          now: now,
          allWeeks: allWeeks,
          knownWeeks: knownWeeks,
          failedWeekIsos: pendingIsos,
          schedule: schedule,
          fallbackReferenceLessons: inMemoryLessons,
        ),
      );
    }

    final failedWeekIsos = <String>{};
    final persistedCompleted =
        Map<String, HeldLessonsWeekSummary>.from(cachedCompleted);
    final batchSize = math.max(1, maxConcurrentFetches);

    for (var i = 0; i < weeksToFetch.length; i += batchSize) {
      final slice = weeksToFetch.sublist(
        i,
        math.min(i + batchSize, weeksToFetch.length),
      );
      var persistedDirty = false;
      await Future.wait(
        slice.map((w) async {
          final iso = _formatDateIso(w.monday);
          try {
            final lessons = await fetchWeekLessons(w.monday, w.sunday)
                .timeout(const Duration(seconds: 12));
            final summary = summarizeWeekLessons(
              weekMonday: w.monday,
              lessons: lessons,
              academicStart: academicStart,
              now: now,
              schedule: schedule,
            );
            // If a completed week had expected school days yet returned zero
            // lessons (e.g. transient empty KRÉTA response), only persist it
            // permanently when the entire week had no teaching days (break).
            final weekHasSchoolDays = _weekHasTeachingDay(
              w.monday,
              w.sunday,
              academicStart: academicStart,
              today: today,
              schedule: schedule,
            );
            knownWeeks[iso] = summary;
            if (w.isCompleted &&
                !isDemo &&
                (!summary.isEmpty || !weekHasSchoolDays)) {
              persistedCompleted[iso] = summary;
              persistedDirty = true;
            }
          } catch (_) {
            failedWeekIsos.add(iso);
          }
        }),
      );

      if (persistedDirty && !isDemo) {
        await _saveCachedWeeks(session, academicStart, persistedCompleted);
      }

      if (onUpdate != null && i + batchSize < weeksToFetch.length) {
        final remainingPendingIsos = <String>{
          ...failedWeekIsos,
          for (var j = i + batchSize; j < weeksToFetch.length; j++)
            _formatDateIso(weeksToFetch[j].monday),
        };
        onUpdate(
          _aggregateWeeks(
            academicStart: academicStart,
            now: now,
            allWeeks: allWeeks,
            knownWeeks: knownWeeks,
            failedWeekIsos: remainingPendingIsos,
            schedule: schedule,
            fallbackReferenceLessons: inMemoryLessons,
          ),
        );
      }
    }

    return _aggregateWeeks(
      academicStart: academicStart,
      now: now,
      allWeeks: allWeeks,
      knownWeeks: knownWeeks,
      failedWeekIsos: failedWeekIsos,
      schedule: schedule,
      fallbackReferenceLessons: inMemoryLessons,
    );
  }

  static bool _weekHasTeachingDay(
    DateTime monday,
    DateTime sunday, {
    required DateTime academicStart,
    required DateTime today,
    SchoolYearSchedule? schedule,
  }) {
    var cursor = monday.isBefore(academicStart) ? academicStart : monday;
    final limit = sunday.isAfter(today) ? today : sunday;
    while (!cursor.isAfter(limit)) {
      if (isSchoolDay(cursor, schedule: schedule)) return true;
      cursor = cursor.add(const Duration(days: 1));
    }
    return false;
  }
}
