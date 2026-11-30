import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:kreta_api/kreta_api.dart';

import 'kreta_client.dart';
import 'school_year_schedule_service.dart';
import '../widgets/period_countdown_badge.dart'
    show isInactivePlaceholderLesson, isLessonCancelled, sanitizeKretaString;

/// Deterministic summary produced by [SubjectLessonCounter.countHeldLessons].
class SubjectLessonCountResult {
  final DateTime academicYearStart;
  final DateTime referenceTime;
  final Map<String, int> bySubjectUid;
  final Map<String, int> byNormalizedSubjectName;
  final int totalDeduplicatedHeldLessons;
  final int duplicatesRemoved;
  final int futureLessonsExcluded;
  final int cancelledLessonsExcluded;
  final int nonSchoolDayLessonsExcluded;

  const SubjectLessonCountResult({
    required this.academicYearStart,
    required this.referenceTime,
    required this.bySubjectUid,
    required this.byNormalizedSubjectName,
    required this.totalDeduplicatedHeldLessons,
    required this.duplicatesRemoved,
    required this.futureLessonsExcluded,
    required this.cancelledLessonsExcluded,
    required this.nonSchoolDayLessonsExcluded,
  });

  /// Returns the counted held lessons for a subject, preferring strict
  /// `Tantargy.Uid` match and falling back to normalized `Tantargy.Nev`.
  int? countFor({
    String? subjectUid,
    String? rawSubjectName,
    String? resolvedSubjectName,
  }) {
    final cleanUid = sanitizeKretaString(subjectUid);
    if (cleanUid.isNotEmpty) {
      final exact = bySubjectUid[cleanUid] ?? bySubjectUid[cleanUid.toLowerCase()];
      if (exact != null && exact > 0) return exact;
    }
    final normRaw = SubjectLessonCounter.normalizeSubjectKey(rawSubjectName);
    if (normRaw.isNotEmpty) {
      final v = byNormalizedSubjectName[normRaw];
      if (v != null && v > 0) return v;
    }
    final normResolved =
        SubjectLessonCounter.normalizeSubjectKey(resolvedSubjectName);
    if (normResolved.isNotEmpty) {
      final v = byNormalizedSubjectName[normResolved];
      if (v != null && v > 0) return v;
    }
    return null;
  }

  /// Resolves the held lesson count for a subject while mathematically
  /// guaranteeing `totalHeldLessons >= missedLessons`.
  int resolvedCountWithFloor({
    String? subjectUid,
    String? rawSubjectName,
    String? resolvedSubjectName,
    required int missedLessons,
  }) {
    final counted = countFor(
          subjectUid: subjectUid,
          rawSubjectName: rawSubjectName,
          resolvedSubjectName: resolvedSubjectName,
        ) ??
        0;
    return math.max(counted, missedLessons);
  }
}

/// Deterministic, calendar-aware, deduplicated held-lesson counter for KRÉTA
/// timetables (`OrarendElemek`) and absence percentage denominators.
///
/// Guarantees:
/// 1. Strict deduplication by `(calendarDate, periodNumber, subjectKey)` (or
///    `uid` / start minute when `periodNumber` is absent) so parallel group
///    splits (`Csoport`) or overlapping cache queries NEVER double-count.
/// 2. Strict held-lesson filtering:
///    - `lessonDate >= firstSchoolDayOfYear` (`Tanév rendje` "Első tanítási nap")
///    - `lessonEndTime <= now` (never counts ongoing/future lessons)
///    - Date is a teaching day according to `Tanév rendje` (excludes breaks,
///      national holidays, non-teaching days, and regular weekends; honors
///      working Saturdays)
///    - Lesson is NOT cancelled (`!isLessonCancelled`) and NOT a placeholder.
/// 3. Absences (`igazolt`, `igazolandó`, `igazolatlan`) are NEVER subtracted.
/// 4. Floor guarantee: `totalHeldLessons >= totalMissedLessons`.
class SubjectLessonCounter {
  const SubjectLessonCounter._();

  static String normalizeSubjectKey(String? raw) {
    final cleaned = sanitizeKretaString(raw);
    if (cleaned.isEmpty) return '';
    return cleaned.replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
  }

  static String formatDateYmd(DateTime dt) {
    final local = dt.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Canonical subject identifier preferring `Tantargy.Uid` (lowercased), then
  /// normalized `Tantargy.Nev` / `lesson.name`.
  static String canonicalSubjectKey(Lesson lesson) {
    final uid = sanitizeKretaString(lesson.subject?.uid);
    if (uid.isNotEmpty) {
      return 'uid:${uid.toLowerCase()}';
    }
    final normName = normalizeSubjectKey(lesson.subject?.name ?? lesson.name);
    if (normName.isNotEmpty) {
      return 'name:$normName';
    }
    return 'unknown';
  }

  /// Resolves the lesson's local end timestamp safely (falling back to
  /// `start + 45min` if KRÉTA returns an invalid `end <= start`).
  static DateTime effectiveLessonEnd(Lesson lesson) {
    final startLocal = lesson.start.toLocal();
    final endLocal = lesson.end.toLocal();
    if (endLocal.isAfter(startLocal)) {
      return endLocal;
    }
    return startLocal.add(const Duration(minutes: 45));
  }

  /// Strict deduplication key collapsing parallel group splits (`Csoport`) and
  /// overlapping cache queries into a single held-lesson slot per subject per
  /// `(calendarDate, periodNumber)`.
  static String deduplicationKey(Lesson lesson) {
    final startLocal = lesson.start.toLocal();
    final dateYmd = formatDateYmd(startLocal);
    final subjectKey = canonicalSubjectKey(lesson);
    final period = lesson.lessonNumber;
    if (period != null) {
      return 'slot:$dateYmd|p:$period|$subjectKey';
    }
    final cleanUid = sanitizeKretaString(lesson.uid);
    if (cleanUid.isNotEmpty) {
      return 'uid:$cleanUid';
    }
    final hh = startLocal.hour.toString().padLeft(2, '0');
    final mm = startLocal.minute.toString().padLeft(2, '0');
    return 'time:$dateYmd|$hh:$mm|$subjectKey';
  }

  /// Resolves the first teaching day of the academic year containing [now]
  /// from [schedule] (`Tanév rendje` "Első tanítási nap"), falling back to
  /// [KretaClient.getFirstSchoolDay].
  static DateTime resolveFirstSchoolDay(
    DateTime now, {
    SchoolYearSchedule? schedule,
  }) {
    final localNow = now.toLocal();
    final fallback =
        DateUtils.dateOnly(KretaClient.getFirstSchoolDay(localNow));
    final effectiveSchedule = schedule ??
        SchoolYearScheduleService.buildNationalHungarianSchedule(
          SchoolYearScheduleService.resolveSchoolYearStart(localNow),
        );
    for (final event in effectiveSchedule.events) {
      final lower = event.title.trim().toLowerCase();
      final isFirstDay = lower.contains('első tanítási') ||
          lower.contains('elso tanitasi') ||
          lower.contains('tanév első');
      if (!isFirstDay) continue;
      final candidate = DateUtils.dateOnly(event.startDate.toLocal());
      if (candidate.year == fallback.year &&
          candidate.month >= 8 &&
          candidate.month <= 10) {
        return candidate;
      }
    }
    return fallback;
  }

  /// Returns `true` when [day] is an actual teaching school day according to
  /// [schedule] (excluding breaks, national holidays, `tanitasNelkuliNapok`,
  /// and regular weekends while honoring working Saturdays).
  static bool isSchoolTeachingDay(
    DateTime day, {
    SchoolYearSchedule? schedule,
  }) {
    final d = DateUtils.dateOnly(day.toLocal());
    final effectiveSchedule = schedule ??
        SchoolYearScheduleService.buildNationalHungarianSchedule(
          SchoolYearScheduleService.resolveSchoolYearStart(d),
        );
    for (final event in effectiveSchedule.events) {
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
    return d.weekday >= DateTime.monday && d.weekday <= DateTime.friday;
  }

  /// Returns `true` iff [lesson] is a genuine, non-cancelled, non-placeholder
  /// lesson that took place on a teaching day between [firstSchoolDay] and
  /// [now] with `lessonEndTime <= now`.
  static bool isLessonActuallyHeld(
    Lesson lesson, {
    required DateTime firstSchoolDay,
    required DateTime now,
    SchoolYearSchedule? schedule,
    bool enforceCalendarSchoolDay = true,
  }) {
    if (isInactivePlaceholderLesson(lesson)) return false;
    if (isLessonCancelled(lesson)) return false;

    final localNow = now.toLocal();
    final startLocal = lesson.start.toLocal();
    final endLocal = effectiveLessonEnd(lesson);

    // Strictly exclude lessons that have not yet finished (later today or future).
    if (endLocal.isAfter(localNow)) return false;

    final lessonDay = DateUtils.dateOnly(startLocal);
    final startBoundary = DateUtils.dateOnly(firstSchoolDay.toLocal());
    if (lessonDay.isBefore(startBoundary)) return false;

    if (enforceCalendarSchoolDay &&
        !isSchoolTeachingDay(lessonDay, schedule: schedule)) {
      return false;
    }

    return true;
  }

  /// Computes exact deduplicated held lesson counts across [lessons].
  ///
  /// - Never subtracts absences (`igazolt`, `igazolandó`, `igazolatlan`).
  /// - Optionally enforces `totalHeldLessons >= missedLessons` via
  ///   [missedLessonsBySubjectKey] (keys matching either subject UID or
  ///   normalized subject name).
  static SubjectLessonCountResult countHeldLessons({
    required Iterable<Lesson> lessons,
    DateTime? nowOverride,
    SchoolYearSchedule? schedule,
    DateTime? firstSchoolDayOverride,
    bool enforceCalendarSchoolDay = true,
    Map<String, int>? missedLessonsBySubjectKey,
  }) {
    final now = (nowOverride ?? DateTime.now()).toLocal();
    final firstDay = DateUtils.dateOnly(
      (firstSchoolDayOverride ?? resolveFirstSchoolDay(now, schedule: schedule))
          .toLocal(),
    );

    final byUid = <String, int>{};
    final byName = <String, int>{};
    final seenSlots = <String>{};

    var totalHeld = 0;
    var duplicatesRemoved = 0;
    var futureExcluded = 0;
    var cancelledExcluded = 0;
    var nonSchoolDayExcluded = 0;

    for (final lesson in lessons) {
      if (isInactivePlaceholderLesson(lesson)) continue;
      if (isLessonCancelled(lesson)) {
        cancelledExcluded++;
        continue;
      }

      final startLocal = lesson.start.toLocal();
      final endLocal = effectiveLessonEnd(lesson);
      if (endLocal.isAfter(now)) {
        futureExcluded++;
        continue;
      }

      final lessonDay = DateUtils.dateOnly(startLocal);
      if (lessonDay.isBefore(firstDay)) {
        continue;
      }

      if (enforceCalendarSchoolDay &&
          !isSchoolTeachingDay(lessonDay, schedule: schedule)) {
        nonSchoolDayExcluded++;
        continue;
      }

      final dedupe = deduplicationKey(lesson);
      if (!seenSlots.add(dedupe)) {
        duplicatesRemoved++;
        continue;
      }

      totalHeld++;

      final uid = sanitizeKretaString(lesson.subject?.uid).toLowerCase();
      if (uid.isNotEmpty) {
        byUid[uid] = (byUid[uid] ?? 0) + 1;
      }
      final normName = normalizeSubjectKey(lesson.subject?.name ?? lesson.name);
      if (normName.isNotEmpty) {
        byName[normName] = (byName[normName] ?? 0) + 1;
      }
    }

    // Apply floor guarantee if caller supplied per-subject missed counts.
    if (missedLessonsBySubjectKey != null) {
      missedLessonsBySubjectKey.forEach((rawKey, missed) {
        if (missed <= 0) return;
        final lower = rawKey.trim().toLowerCase();
        if (lower.startsWith('uid:')) {
          final uid = lower.substring(4);
          byUid[uid] = math.max(byUid[uid] ?? 0, missed);
        } else if (lower.startsWith('name:')) {
          final name = normalizeSubjectKey(lower.substring(5));
          if (name.isNotEmpty) {
            byName[name] = math.max(byName[name] ?? 0, missed);
          }
        } else if (byUid.containsKey(lower)) {
          byUid[lower] = math.max(byUid[lower] ?? 0, missed);
        } else {
          final norm = normalizeSubjectKey(rawKey);
          if (norm.isNotEmpty) {
            byName[norm] = math.max(byName[norm] ?? 0, missed);
          }
        }
      });
    }

    return SubjectLessonCountResult(
      academicYearStart: firstDay,
      referenceTime: now,
      bySubjectUid: Map<String, int>.unmodifiable(byUid),
      byNormalizedSubjectName: Map<String, int>.unmodifiable(byName),
      totalDeduplicatedHeldLessons: totalHeld,
      duplicatesRemoved: duplicatesRemoved,
      futureLessonsExcluded: futureExcluded,
      cancelledLessonsExcluded: cancelledExcluded,
      nonSchoolDayLessonsExcluded: nonSchoolDayExcluded,
    );
  }
}
