import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kreta_api/kreta_api.dart';

import '../providers/app_providers.dart';
import '../utils/platform_support.dart';
import '../widgets/period_countdown_badge.dart' show isLessonCancelled;
import 'kreta_notification_service.dart';
import 'token_storage_service.dart';

/// Represents a single afternoon reminder scheduled 1 day before one or more
/// incomplete homeworks' due date.
class HomeworkReminderCandidate {
  final DateTime triggerAt;
  final DateTime dueDate;
  final List<Homework> incompleteHomeworks;
  final List<String> homeworkKeys;
  final String title;
  final String body;
  final String payloadJson;

  const HomeworkReminderCandidate({
    required this.triggerAt,
    required this.dueDate,
    required this.incompleteHomeworks,
    required this.homeworkKeys,
    required this.title,
    required this.body,
    required this.payloadJson,
  });

  Map<String, dynamic> toNativeMap() => <String, dynamic>{
        'triggerAtMs': triggerAt.millisecondsSinceEpoch,
        'dueDateIso': DateUtils.dateOnly(dueDate).toIso8601String(),
        'homeworkKeys': homeworkKeys,
        'title': title,
        'body': body,
        'payloadJson': payloadJson,
      };
}

/// Schedules smart afternoon local notifications 1 day before any incomplete
/// homework's due date, dynamically timed `N` hours (default 2h) after the
/// student's last class ends on that day (or 15:00 if no classes that day).
class HomeworkReminderService {
  HomeworkReminderService._();

  static final HomeworkReminderService instance = HomeworkReminderService._();

  static const MethodChannel _channel =
      MethodChannel(kKretaNotificationChannelName);

  static const int defaultHoursAfterLastClass = 2;
  static const int fallbackHourWhenNoClasses = 15;
  static const int fallbackMinuteWhenNoClasses = 0;

  List<Homework> _lastHomeworks = const <Homework>[];
  List<Lesson> _lastLessons = const <Lesson>[];
  UserProfilePrefs? _lastPrefs;
  String _lastAccountKey = 'default';

  /// Pure computation returning upcoming afternoon reminders sorted by trigger
  /// time (up to [maxReminders] upcoming due dates).
  static List<HomeworkReminderCandidate> computeUpcomingReminders({
    required List<Homework> homeworks,
    required List<Lesson> lessons,
    required Set<String> completedHomeworkIds,
    int hoursAfterLastClass = defaultHoursAfterLastClass,
    UserProfilePrefs? prefs,
    DateTime? nowOverride,
    int maxReminders = 7,
  }) {
    final now = (nowOverride ?? DateTime.now()).toLocal();
    final today = DateUtils.dateOnly(now);
    final clampedHours = hoursAfterLastClass.clamp(1, 6);

    // 1. Keep only incomplete homeworks due strictly after today.
    final groupedByDueDate = <DateTime, List<Homework>>{};
    for (final hw in homeworks) {
      if (hw.isDone) continue;
      final key = SettingsProvider.homeworkCompletionKey(hw);
      if (completedHomeworkIds.contains(key)) continue;
      final dueLocal = DateUtils.dateOnly(hw.dueDate.toLocal());
      if (!dueLocal.isAfter(today)) continue;
      groupedByDueDate.putIfAbsent(dueLocal, () => <Homework>[]).add(hw);
    }
    if (groupedByDueDate.isEmpty) return const <HomeworkReminderCandidate>[];

    // 2. Index the last non-cancelled class end time per local calendar date.
    final lastClassEndByDay = <DateTime, DateTime>{};
    for (final lesson in lessons) {
      if (isLessonCancelled(lesson)) continue;
      final endLocal = lesson.end.toLocal();
      final day = DateUtils.dateOnly(endLocal);
      final existing = lastClassEndByDay[day];
      if (existing == null || endLocal.isAfter(existing)) {
        lastClassEndByDay[day] = endLocal;
      }
    }

    final sortedDueDates = groupedByDueDate.keys.toList()..sort();
    final results = <HomeworkReminderCandidate>[];

    for (final dueDate in sortedDueDates) {
      final hwsForDue = groupedByDueDate[dueDate]!;
      final reminderDay = DateTime(dueDate.year, dueDate.month, dueDate.day - 1);
      final lastClassEnd = lastClassEndByDay[reminderDay];

      DateTime triggerAt;
      if (lastClassEnd != null) {
        triggerAt = lastClassEnd.add(Duration(hours: clampedHours));
        final latestAllowed = DateTime(
          reminderDay.year,
          reminderDay.month,
          reminderDay.day,
          21,
          30,
        );
        if (triggerAt.isAfter(latestAllowed)) {
          triggerAt = latestAllowed;
        }
      } else {
        triggerAt = DateTime(
          reminderDay.year,
          reminderDay.month,
          reminderDay.day,
          fallbackHourWhenNoClasses,
          fallbackMinuteWhenNoClasses,
        );
      }

      if (!triggerAt.isAfter(now)) continue;

      final firstHw = hwsForDue.first;
      final rawSubj = firstHw.subjectName.trim().isNotEmpty
          ? firstHw.subjectName.trim()
          : firstHw.subject.name.trim();
      final resolvedSubj = prefs != null && rawSubj.isNotEmpty
          ? prefs.resolveSubjectName(rawSubj, firstHw.subject.uid)
          : rawSubj;
      final count = hwsForDue.length;
      final body = count == 1 && resolvedSubj.isNotEmpty
          ? 'Helószia! Még nincs kész a holnapi $resolvedSubj házid 📚'
          : 'Helószia! Még nincs kész minden házid holnapra ($count db) 📚';

      final payload = NotificationDeepLinkPayload(
        type: 'homework',
        id: firstHw.uid.trim(),
        date: dueDate.toIso8601String(),
      ).toJsonString();

      results.add(
        HomeworkReminderCandidate(
          triggerAt: triggerAt,
          dueDate: dueDate,
          incompleteHomeworks: List<Homework>.unmodifiable(hwsForDue),
          homeworkKeys: [
            for (final hw in hwsForDue)
              SettingsProvider.homeworkCompletionKey(hw),
          ],
          title: 'Házi feladat emlékeztető',
          body: body,
          payloadJson: payload,
        ),
      );
      if (results.length >= maxReminders) break;
    }

    return results;
  }

  /// Computes and pushes the latest homework due-date reminders to Android
  /// `AlarmManager` / iOS `UNUserNotificationCenter`.
  Future<void> syncReminders({
    required List<Homework> homeworks,
    required List<Lesson> lessons,
    required Set<String> completedHomeworkIds,
    required UserProfilePrefs prefs,
    String accountKey = 'default',
    DateTime? nowOverride,
  }) async {
    _lastHomeworks = List<Homework>.unmodifiable(homeworks);
    _lastLessons = List<Lesson>.unmodifiable(lessons);
    _lastPrefs = prefs;
    _lastAccountKey = accountKey;

    if (!isAndroidPlatform && !isIOSPlatform) return;

    if (!prefs.homeworkReminderEnabled || prefs.demoModeEnabled) {
      await cancelAll();
      return;
    }

    final candidates = computeUpcomingReminders(
      homeworks: homeworks,
      lessons: lessons,
      completedHomeworkIds: completedHomeworkIds,
      hoursAfterLastClass: prefs.homeworkReminderHoursAfterSchool,
      prefs: prefs,
      nowOverride: nowOverride,
    );

    if (candidates.isEmpty) {
      await cancelAll();
      return;
    }

    try {
      await _channel.invokeMethod<void>(
        'scheduleHomeworkReminders',
        <String, dynamic>{
          'accountKey': accountKey,
          'completedHomeworkIds': completedHomeworkIds.toList(growable: false),
          'appIconPreset': prefs.appIconPreset,
          'reminders': [for (final c in candidates) c.toNativeMap()],
        },
      );
    } catch (_) {}
  }

  /// Re-syncs reminders immediately when the user toggles a homework checkbox
  /// or changes the homework reminder setting in Settings.
  Future<void> resyncWithCachedData({
    required Set<String> completedHomeworkIds,
    UserProfilePrefs? prefsOverride,
    String? accountKeyOverride,
  }) async {
    final prefs = prefsOverride ?? _lastPrefs;
    if (prefs == null) return;
    await syncReminders(
      homeworks: _lastHomeworks,
      lessons: _lastLessons,
      completedHomeworkIds: completedHomeworkIds,
      prefs: prefs,
      accountKey: accountKeyOverride ?? _lastAccountKey,
    );
  }

  Future<void> cancelAll() async {
    if (!isAndroidPlatform && !isIOSPlatform) return;
    try {
      await _channel.invokeMethod<void>('cancelHomeworkReminders');
    } catch (_) {}
  }

  void clearMemoryCache() {
    _lastHomeworks = const <Homework>[];
    _lastLessons = const <Lesson>[];
  }
}
