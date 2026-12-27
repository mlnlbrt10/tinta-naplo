import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show DateUtils;
import 'package:flutter/services.dart';
import 'package:kreta_api/kreta_api.dart';

import '../theme/oled_theme.dart';
import '../utils/platform_support.dart';
import '../widgets/period_countdown_badge.dart';
import 'demo_data_service.dart';
import 'kreta_client.dart';
import 'token_storage_service.dart';

/// Shared bridge synchronizing Tinta Napló's active timetable, theme accent,
/// and Live Activity toggle state to Android `"tinta_home_widget_prefs"` so
/// the `2x1` / `2x2` Home Screen Widgets and Samsung Now Bar / Live Activity
/// stay aligned in real time (including in Demó mód).
class HomeWidgetSyncService {
  HomeWidgetSyncService._({MethodChannel? channel})
      : _channel =
            channel ?? const MethodChannel('hu.mlnlbrt.tintanaplo/home_widget');

  @visibleForTesting
  factory HomeWidgetSyncService.forTest(MethodChannel channel) =>
      HomeWidgetSyncService._(channel: channel);

  static final HomeWidgetSyncService instance = HomeWidgetSyncService._();

  /// Fallback Tinta cyan accent (`#38BDF8`) when no seed color override is active.
  static const int defaultAccentColorArgb = 0xFF38BDF8;

  final MethodChannel _channel;
  final Map<DateTime, List<Lesson>> _cachedLessonsByDate =
      <DateTime, List<Lesson>>{};
  bool? _cachedDemoMode;
  DateTime? _lastUpcomingFetchAt;
  bool? _lastUpcomingFetchDemo;
  Future<void>? _inFlightUpcomingFetch;
  bool _initialized = false;

  /// Increments whenever the native widget or Live Activity asks to open `Órarend`.
  final ValueNotifier<int> openTimetableSignal = ValueNotifier<int>(0);

  /// Increments whenever the native Homework Home Screen Widget asks to open
  /// the Homework filter view.
  final ValueNotifier<int> openHomeworkSignal = ValueNotifier<int>(0);

  List<Homework> _cachedHomeworks = const <Homework>[];
  UserProfilePrefs? _cachedHomeworkPrefs;
  Color? _cachedHomeworkAccent;

  /// Binds incoming native-to-Flutter callbacks (e.g., widget/notification tap
  /// on a warm instance opening `Órarend` or `Házik`). Safe to call repeatedly.
  void initialize() {
    if ((!isAndroidPlatform && !isIOSPlatform) || _initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'openTimetableTab') {
        openTimetableSignal.value++;
      } else if (call.method == 'openHomeworkTab') {
        openHomeworkSignal.value++;
      }
    });
  }

  /// Resolves the active accent ARGB color aligned with Tinta Napló themes.
  static int resolveAccentColorArgb(
    UserProfilePrefs prefs, {
    Color? themePrimary,
  }) {
    if (prefs.uwuModeEnabled) return OledTheme.uwuPastelPink.toARGB32();
    if (themePrimary != null) return themePrimary.toARGB32();
    return prefs.seedColorValue;
  }

  int _cacheGeneration = 0;

  /// Clears in-memory lesson buckets (e.g. during logout or mode switch).
  void clearMemoryCache() {
    _cacheGeneration++;
    _cachedLessonsByDate.clear();
    _cachedHomeworks = const <Homework>[];
    _cachedHomeworkPrefs = null;
    _cachedHomeworkAccent = null;
    _cachedDemoMode = null;
    _lastUpcomingFetchAt = null;
    _lastUpcomingFetchDemo = null;
    _inFlightUpcomingFetch = null;
  }

  /// Synchronizes [lessons] immediately into Android `"tinta_home_widget_prefs"`
  /// and broadcasts `ACTION_TINTA_LIVE_UPDATE`.
  Future<bool> syncFromLessons(
    List<Lesson> lessons, {
    required UserProfilePrefs prefs,
    Color? themeAccent,
    bool mergeWithExisting = true,
    DateTime? nowOverride,
  }) async {
    final now = (nowOverride ?? DateTime.now()).toLocal();
    final today = DateUtils.dateOnly(now);

    if (!mergeWithExisting ||
        (_cachedDemoMode != null && _cachedDemoMode != prefs.demoModeEnabled)) {
      _cachedLessonsByDate.clear();
    }
    _cachedDemoMode = prefs.demoModeEnabled;

    // Group incoming lessons by local calendar date and replace per-day buckets
    // cleanly so cancelled/rescheduled shifts overwrite stale slots on that day.
    final grouped = <DateTime, List<Lesson>>{};
    for (final lesson in lessons) {
      if (isInactivePlaceholderLesson(lesson)) continue;
      final day = DateUtils.dateOnly(lesson.start.toLocal());
      grouped.putIfAbsent(day, () => <Lesson>[]).add(lesson);
    }
    for (final entry in grouped.entries) {
      _cachedLessonsByDate[entry.key] = entry.value;
    }

    // Prune days outside `[today .. today + 10 days]`.
    final horizon = today.add(const Duration(days: 10));
    _cachedLessonsByDate.removeWhere(
      (date, _) => date.isBefore(today) || date.isAfter(horizon),
    );

    final consolidated = <Lesson>[];
    final sortedDays = _cachedLessonsByDate.keys.toList()..sort();
    for (final d in sortedDays) {
      consolidated.addAll(_cachedLessonsByDate[d]!);
    }

    final payload = buildTimetablePayload(
      consolidated,
      prefs: prefs,
      themeAccent: themeAccent,
      now: now,
    );
    return _pushTimetablePayload(
      payload,
      preserveExistingLessonsIfEmpty: consolidated.isEmpty,
    );
  }

  /// Synchronizes immediately using [dashboard.todaysLessons], and asynchronously
  /// fetches today + next 7 days so the widget/Live Activity knows the next school
  /// day (even on Friday afternoon or Sunday evening).
  Future<void> syncFromDashboard({
    required DashboardData dashboard,
    required KretaClient kretaClient,
    required UserProfilePrefs prefs,
    Color? themeAccent,
    DateTime? nowOverride,
    bool forceUpcomingRefresh = false,
  }) async {
    final now = (nowOverride ?? DateTime.now()).toLocal();
    final isDemo =
        prefs.demoModeEnabled || DemoDataService.isDemoSession(dashboard.activeSession);

    await syncFromLessons(
      dashboard.todaysLessons,
      prefs: prefs,
      themeAccent: themeAccent,
      mergeWithExisting: _cachedDemoMode == isDemo,
      nowOverride: now,
    );

    final recentlyFetched = _lastUpcomingFetchAt != null &&
        _lastUpcomingFetchDemo == isDemo &&
        now.difference(_lastUpcomingFetchAt!).abs() <
            const Duration(minutes: 10);
    if (!forceUpcomingRefresh && recentlyFetched) {
      return;
    }

    if (_inFlightUpcomingFetch != null) {
      return;
    }

    final today = DateUtils.dateOnly(now);
    final futureEnd = today.add(const Duration(days: 7));
    final fetchGen = _cacheGeneration;
    late final Future<void> fetchFuture;
    fetchFuture = () async {
      try {
        // Skip background network fetch if session already requires re-auth
        // so widget prefetch never spams token refreshes or triggers auth errors.
        if (!isDemo && TokenStorageService.reauthRequiredNotifier.value != null) {
          return;
        }
        final rangeLessons = isDemo
            ? DemoDataService.instance.buildTimetableForRange(
                today,
                futureEnd,
                nowOverride: now,
              )
            : await kretaClient.fetchTimetableForRange(
                dashboard.activeSession,
                from: today,
                to: futureEnd,
              );
        // Abort if logout or demo toggle happened while in flight.
        if (_cacheGeneration != fetchGen) return;
        _lastUpcomingFetchAt = now;
        _lastUpcomingFetchDemo = isDemo;
        await syncFromLessons(
          rangeLessons,
          prefs: prefs,
          themeAccent: themeAccent,
          mergeWithExisting: true,
          nowOverride: now,
        );
      } catch (_) {
        // Non-critical background enrichment for next school day; keep today's data.
      } finally {
        if (identical(_inFlightUpcomingFetch, fetchFuture)) {
          _inFlightUpcomingFetch = null;
        }
      }
    }();
    _inFlightUpcomingFetch = fetchFuture;
  }

  /// Pushes updated theme/Live Activity prefs using already-cached lessons
  /// (and regenerates Demo lessons if Demó mód is active and cache is empty).
  Future<bool> syncPreferencesWithCachedLessons({
    required UserProfilePrefs prefs,
    Color? themeAccent,
    DateTime? nowOverride,
  }) async {
    final now = (nowOverride ?? DateTime.now()).toLocal();
    final today = DateUtils.dateOnly(now);
    if (prefs.demoModeEnabled &&
        (_cachedDemoMode != true || _cachedLessonsByDate.isEmpty)) {
      final demoRange = DemoDataService.instance.buildTimetableForRange(
        today,
        today.add(const Duration(days: 7)),
        nowOverride: now,
      );
      return syncFromLessons(
        demoRange,
        prefs: prefs,
        themeAccent: themeAccent,
        mergeWithExisting: false,
        nowOverride: now,
      );
    }

    final consolidated = <Lesson>[];
    final sortedDays = _cachedLessonsByDate.keys.toList()..sort();
    for (final d in sortedDays) {
      consolidated.addAll(_cachedLessonsByDate[d]!);
    }
    final payload = buildTimetablePayload(
      consolidated,
      prefs: prefs,
      themeAccent: themeAccent,
      now: now,
    );
    return _pushTimetablePayload(
      payload,
      preserveExistingLessonsIfEmpty: consolidated.isEmpty,
    );
  }

  /// Builds the serialized JSON payload for Android `"tinta_home_widget_prefs"`.
  ///
  /// Includes today's lessons and the upcoming school day's lessons (up to 7 days
  /// ahead), preserving cancelled & substituted flags and custom subject renames.
  static Map<String, Object?> buildTimetablePayload(
    List<Lesson> lessons, {
    required UserProfilePrefs prefs,
    Color? themeAccent,
    DateTime? now,
  }) {
    final localNow = (now ?? DateTime.now()).toLocal();
    final today = DateUtils.dateOnly(localNow);
    final accentArgb = resolveAccentColorArgb(prefs, themePrimary: themeAccent);

    final deduped = <String, Lesson>{};
    for (final lesson in lessons) {
      if (isInactivePlaceholderLesson(lesson)) continue;
      final startLocal = lesson.start.toLocal();
      final day = DateUtils.dateOnly(startLocal);
      if (day.isBefore(today)) continue;
      final key =
          '${day.toIso8601String()}_${lesson.uid}_${startLocal.millisecondsSinceEpoch}';
      deduped[key] = lesson;
    }

    final sorted = deduped.values.toList()
      ..sort((a, b) => a.start.toLocal().compareTo(b.start.toLocal()));

    // Keep today's lessons + all lessons of the next school day (or up to 64 total
    // lessons across upcoming days so weekends and holiday gaps stay populated).
    DateTime? nextSchoolDay;
    for (final l in sorted) {
      final d = DateUtils.dateOnly(l.start.toLocal());
      if (d.isAfter(today)) {
        nextSchoolDay = d;
        break;
      }
    }

    final scoped = <Lesson>[];
    for (final l in sorted) {
      final d = DateUtils.dateOnly(l.start.toLocal());
      if (d == today ||
          (nextSchoolDay != null && d == nextSchoolDay) ||
          scoped.length < 36) {
        scoped.add(l);
      }
      if (scoped.length >= 80) break;
    }

    final serializedLessons = scoped
        .map((lesson) => serializeLesson(lesson, prefs: prefs))
        .toList(growable: false);

    return <String, Object?>{
      'updatedAtMs': localNow.millisecondsSinceEpoch,
      'accentColorArgb': accentArgb,
      'liveActivityEnabled': prefs.liveActivityEnabled,
      'hideCancelledLessons': prefs.hideCancelledLessons,
      'isDemoMode': prefs.demoModeEnabled,
      'lessons': serializedLessons,
    };
  }

  /// Serializes a single [Lesson] with resolved subject name and status flags.
  static Map<String, Object?> serializeLesson(
    Lesson lesson, {
    required UserProfilePrefs prefs,
  }) {
    final startLocal = lesson.start.toLocal();
    final endLocal = lesson.end.toLocal();
    final rawSubject = sanitizeKretaString(lesson.subject?.name ?? lesson.name);
    final subject =
        prefs.resolveSubjectName(rawSubject, lesson.subject?.uid).trim();
    final validSubRaw = validSubstituteTeacherForLesson(lesson);
    final subTeacher =
        validSubRaw != null ? prefs.resolveTeacherName(validSubRaw).trim() : '';
    final teacher = prefs.resolveTeacherName(lesson.teacher).trim();
    final cancelled = isLessonCancelled(lesson);
    final substituted = isLessonSubstituted(lesson);
    final day = DateUtils.dateOnly(startLocal);
    final dateKey =
        '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

    return <String, Object?>{
      'uid': lesson.uid,
      'period': lesson.lessonNumber ?? 0,
      'subject': subject.isEmpty ? 'Óra' : subject,
      'room': sanitizeKretaString(lesson.roomName),
      'teacher': substituted && subTeacher.isNotEmpty ? subTeacher : teacher,
      'originalTeacher': teacher,
      'substituteTeacher': subTeacher,
      'startMs': startLocal.millisecondsSinceEpoch,
      'endMs': endLocal.millisecondsSinceEpoch,
      'cancelled': cancelled,
      'substituted': substituted,
      'dateKey': dateKey,
    };
  }

  Future<bool> _pushTimetablePayload(
    Map<String, Object?> payload, {
    bool preserveExistingLessonsIfEmpty = true,
  }) async {
    if (!isAndroidPlatform && !isIOSPlatform) return false;
    try {
      final ok = await _channel.invokeMethod<bool>(
        'syncTimetableData',
        <String, Object?>{
          'timetableJson': jsonEncode(payload),
          'accentColorArgb': payload['accentColorArgb'],
          'liveActivityEnabled': payload['liveActivityEnabled'],
          'updatedAtMs': payload['updatedAtMs'],
          'preserveExistingLessonsIfEmpty': preserveExistingLessonsIfEmpty,
        },
      );
      return ok ?? true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Toggles `"Live Activity"` on Android (Now Bar / Live Updates) and iOS
  /// (ActivityKit / Dynamic Island), persisting the toggle and refreshing immediately.
  Future<bool> setLiveActivityEnabled(
    bool enabled, {
    bool requestPermissionIfNeeded = true,
  }) async {
    if (!isAndroidPlatform && !isIOSPlatform) return false;
    try {
      final result = await _channel.invokeMethod<bool>(
        'setLiveActivityEnabled',
        <String, Object?>{
          'enabled': enabled,
          'requestPermission': requestPermissionIfNeeded,
        },
      );
      return result ?? enabled;
    } on MissingPluginException {
      return enabled;
    } on PlatformException {
      return false;
    }
  }

  /// Triggers an immediate refresh of the active Live Activity (Android & iOS).
  Future<bool> refreshLiveUpdateNow() async {
    if (!isAndroidPlatform && !isIOSPlatform) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('refreshLiveUpdateNow');
      return ok ?? true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Triggers a one-tap test Live Activity (iOS ActivityKit Dynamic Island /
  /// Lock Screen or Android Now Bar live notification) for Developer Settings.
  Future<bool> triggerTestLiveActivity({
    UserProfilePrefs? prefs,
    Color? themeAccent,
  }) async {
    final accentArgb = prefs != null
        ? resolveAccentColorArgb(prefs, themePrimary: themeAccent)
        : (themeAccent?.toARGB32() ?? defaultAccentColorArgb);
    if (isIOSPlatform) {
      try {
        final ok = await _channel.invokeMethod<bool>(
          'triggerTestLiveActivity',
          <String, Object?>{'accentColorArgb': accentArgb},
        );
        return ok ?? false;
      } on MissingPluginException {
        return false;
      } on PlatformException {
        return false;
      }
    }
    if (isAndroidPlatform) {
      final now = DateTime.now();
      final testLesson = Lesson(
        uid: 'dev_test_live_${now.millisecondsSinceEpoch}',
        date: DateUtils.dateOnly(now).toIso8601String().substring(0, 10),
        start: now.subtract(const Duration(minutes: 10)),
        end: now.add(const Duration(minutes: 35)),
        name: 'Matematika (Teszt)',
        lessonNumber: 3,
        roomName: 'B-204',
        teacher: 'Tinta Napló',
        type: NameUidDesc.EMPTY,
        state: NameUidDesc.EMPTY,
        canStudentEditHomework: false,
        isHomeworkComplete: false,
        attachments: const <NameUid>[],
        isDigitalLesson: false,
        digitalSupportDeviceTypeList: const <String>[],
        createdAt: now,
        lastModifiedAt: now,
      );
      await syncFromLessons(
        <Lesson>[testLesson],
        prefs: (prefs ?? const UserProfilePrefs()).withLiveActivityEnabled(true),
        themeAccent: themeAccent,
        mergeWithExisting: false,
        nowOverride: now,
      );
      return refreshLiveUpdateNow();
    }
    return false;
  }

  /// Checks whether the app may post promoted live notifications / Live Activities.
  Future<bool> canPostPromotedNotifications() async {
    if (!isAndroidPlatform && !isIOSPlatform) return false;
    try {
      final ok = await _channel.invokeMethod<bool>(
        'canPostPromotedNotifications',
      );
      return ok ?? true;
    } on MissingPluginException {
      return true;
    } on PlatformException {
      return true;
    }
  }

  /// Launches Android's per-app Live Notification / Now Bar promotion settings
  /// (`Settings.ACTION_APP_NOTIFICATION_PROMOTION_SETTINGS`).
  Future<bool> openPromotedNotificationSettings() async {
    if (!isAndroidPlatform) return false;
    try {
      final ok = await _channel.invokeMethod<bool>(
        'openPromotedNotificationSettings',
      );
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  static String _hwKey(Homework hw) {
    final uid = hw.uid.trim();
    if (uid.isNotEmpty) return uid;
    return '${hw.subject.uid}_${hw.dueDate.toUtc().toIso8601String()}_${hw.description.hashCode}';
  }

  /// Builds JSON payload for Android's [HomeworkWidgetProvider] containing
  /// upcoming incomplete homeworks sorted by due date.
  static Map<String, Object?> buildHomeworkPayload({
    required List<Homework> homeworks,
    required Set<String> completedHomeworkIds,
    required UserProfilePrefs prefs,
    Color? themeAccent,
    DateTime? nowOverride,
  }) {
    final now = (nowOverride ?? DateTime.now()).toLocal();
    final today = DateUtils.dateOnly(now);
    final accentArgb = resolveAccentColorArgb(prefs, themePrimary: themeAccent);
    final pending = <Homework>[];
    for (final hw in homeworks) {
      if (hw.isDone) continue;
      if (completedHomeworkIds.contains(_hwKey(hw))) continue;
      final due = DateUtils.dateOnly(hw.dueDate.toLocal());
      // Include today's and future incomplete homeworks (plus yesterday's recent due).
      if (due.isBefore(today.subtract(const Duration(days: 1)))) continue;
      pending.add(hw);
    }
    pending.sort((a, b) => a.dueDate.compareTo(b.dueDate));

    return <String, Object?>{
      'updatedAtMs': now.millisecondsSinceEpoch,
      'accentColorArgb': accentArgb,
      'homeworks': [
        for (final hw in pending.take(8))
          <String, Object?>{
            'uid': hw.uid.trim(),
            'subject': prefs.resolveSubjectName(
              hw.subjectName.trim().isNotEmpty
                  ? hw.subjectName.trim()
                  : hw.subject.name.trim(),
              hw.subject.uid,
            ),
            'title': hw.description
                .replaceAll(RegExp(r'\s+'), ' ')
                .trim(),
            'dueMs': hw.dueDate.toLocal().millisecondsSinceEpoch,
          },
      ],
    };
  }

  /// Syncs incomplete upcoming homeworks to Android's `HomeworkWidgetProvider`.
  Future<bool> syncHomeworks({
    required List<Homework> homeworks,
    required Set<String> completedHomeworkIds,
    required UserProfilePrefs prefs,
    Color? themeAccent,
    DateTime? nowOverride,
  }) async {
    _cachedHomeworks = List<Homework>.unmodifiable(homeworks);
    _cachedHomeworkPrefs = prefs;
    _cachedHomeworkAccent = themeAccent;
    if (!isAndroidPlatform) return false;
    final payload = buildHomeworkPayload(
      homeworks: homeworks,
      completedHomeworkIds: completedHomeworkIds,
      prefs: prefs,
      themeAccent: themeAccent,
      nowOverride: nowOverride,
    );
    try {
      final ok = await _channel.invokeMethod<bool>(
        'syncHomeworkData',
        <String, Object?>{
          'homeworkJson': jsonEncode(payload),
          'accentColorArgb': payload['accentColorArgb'],
        },
      );
      return ok ?? true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Re-syncs the Homework Home Screen Widget immediately after toggling a
  /// homework checkbox in-app.
  Future<bool> resyncHomeworksWithCompletedIds(
    Set<String> completedHomeworkIds, {
    UserProfilePrefs? prefsOverride,
  }) async {
    final prefs = prefsOverride ?? _cachedHomeworkPrefs;
    if (!isAndroidPlatform || prefs == null) return false;
    return syncHomeworks(
      homeworks: _cachedHomeworks,
      completedHomeworkIds: completedHomeworkIds,
      prefs: prefs,
      themeAccent: _cachedHomeworkAccent,
    );
  }

  /// Checks whether the app was launched from a Home Widget or Live Activity
  /// notification to open the `Órarend` tab directly.
  Future<bool> consumePendingOpenTimetableTab() async {
    if (!isAndroidPlatform) return false;
    try {
      final pending = await _channel.invokeMethod<bool>(
        'consumePendingOpenTimetableTab',
      );
      return pending ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Checks whether the app was launched from the Homework Home Screen Widget
  /// to open the Homeworks view directly.
  Future<bool> consumePendingOpenHomeworkTab() async {
    if (!isAndroidPlatform) return false;
    try {
      final pending = await _channel.invokeMethod<bool>(
        'consumePendingOpenHomeworkTab',
      );
      return pending ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
