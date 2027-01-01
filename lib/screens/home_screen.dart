import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lgw;
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/app_providers.dart';
import '../services/calendar_sync_service.dart';
import '../services/demo_data_service.dart';
import '../services/github_updater_service.dart';
import '../services/home_widget_sync_service.dart';
import '../services/homework_reminder_service.dart';
import '../services/kreta_client.dart';
import '../services/kreta_notification_service.dart';
import '../services/menetrend_service.dart';
import '../services/school_year_schedule_service.dart';
import '../services/tinta_wrapped_service.dart';
import '../services/token_storage_service.dart';
import '../services/wear_sync_service.dart';
import '../theme/minimalist_tokens.dart';
import '../theme/oled_theme.dart';
import '../utils/greeting_utils.dart';
import '../utils/mommy_helper.dart';
import '../utils/platform_support.dart';
import '../utils/uwu_helper.dart';
import '../widgets/animation_helpers.dart';
import '../widgets/bottom_nav_customizer_sheet.dart';
import '../widgets/christmas_snowfall_overlay.dart';
import '../widgets/expandable_profile_card.dart';
import '../widgets/frosted_inspection_modal.dart';
import '../widgets/glass_card.dart';
import '../widgets/grade_streak_widgets.dart';
import '../widgets/home_summary_card_stack.dart';
import '../widgets/native_ios_glass.dart';
import '../widgets/real_liquid_glass.dart';
import '../widgets/tinta_liquid_glass.dart';
import '../widgets/menetrend_hero_card.dart';
import '../widgets/skeleton_shimmer.dart';
import '../widgets/subject_icon.dart';
import '../widgets/surprise_grade_reveal_modal.dart';
import '../widgets/tinta_error_state.dart';
import '../widgets/tinta_pull_to_refresh.dart';
import '../widgets/tinta_toast.dart';
import 'grades_screen.dart';
import 'more_screen.dart';
import 'school_year_schedule_screen.dart';
import 'timetable_screen.dart';
import 'tinta_wrapped_screen.dart';
import 'webview_login_screen.dart';

/// Filter categories for the unified Főoldal activity feed.
enum ActivityFeedFilter {
  all('Összes', Icons.view_stream_rounded),
  grades('Jegyek', Icons.star_rounded),
  homeworks('Házik', Icons.menu_book_rounded),
  tests('Számonkérések', Icons.assignment_late_rounded);

  final String label;
  final IconData icon;
  const ActivityFeedFilter(this.label, this.icon);
}

/// State machine output for the 'Következő óra' (Next Lesson) Hero Card.
enum NextLessonPhase {
  ongoing,
  beforeFirstWithinTwoHours,
  beforeFirstFarAway,
  betweenLessons,
  completedForToday,
}

class NextLessonStatus {
  final NextLessonPhase phase;
  final Lesson? targetLesson;
  final Lesson? upcomingLesson;
  final Lesson? previousLesson;
  final String headline;
  final String countdownLabel;
  final int remainingLessonsCount;
  final int totalLessonsCount;
  final double remainingFraction;
  final int remainingMinutes;

  const NextLessonStatus({
    required this.phase,
    required this.targetLesson,
    this.upcomingLesson,
    this.previousLesson,
    required this.headline,
    required this.countdownLabel,
    required this.remainingLessonsCount,
    required this.totalLessonsCount,
    this.remainingFraction = 1.0,
    this.remainingMinutes = 0,
  });

  static String formatRemainingLessonsLabel(int remaining) {
    if (remaining <= 0) return 'Ma már nincs több órád!';
    if (remaining == 1) return 'Már csak 1 órád van hátra';
    return 'Még $remaining órád van hátra';
  }

  static String formatFirstLessonCountdown(Duration remaining) {
    if (remaining.isNegative || remaining == Duration.zero) {
      return 'Kezdés: hamarosan';
    }
    final totalSeconds = remaining.inSeconds;
    if (totalSeconds < 60) {
      return 'Kezdés: ${totalSeconds.clamp(1, 59)}mp múlva';
    }
    final totalMinutes = totalSeconds ~/ 60;
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;
    if (hours >= 1) {
      return minutes > 0
          ? 'Kezdés: $hoursó ${minutes}p múlva'
          : 'Kezdés: $hoursó múlva';
    }
    return 'Kezdés: ${minutes}p múlva';
  }

  /// Evaluates the 'Következő óra' card state machine comparing local
  /// `KezdetIdopont` (`lesson.start.toLocal()`) and `VegIdopont` (`lesson.end.toLocal()`)
  /// against [now], normalized by [DateUtils.dateOnly].
  static NextLessonStatus evaluate(
    List<Lesson> lessons,
    DateTime now, {
    UserProfilePrefs? prefs,
  }) {
    final localNow = now.toLocal();
    final todayDate = DateUtils.dateOnly(localNow);
    final todaysMatches = lessons
        .where((l) => DateUtils.dateOnly(l.start.toLocal()) == todayDate)
        .toList();
    final scopedLessons = todaysMatches.isNotEmpty ? todaysMatches : lessons;
    final activeLessons = scopedLessons
        .where((l) => !isLessonCancelled(l))
        .toList()
      ..sort((a, b) => a.start.toLocal().compareTo(b.start.toLocal()));

    final totalCount = activeLessons.length;
    final remainingLessons = activeLessons
        .where((l) => l.end.toLocal().isAfter(localNow))
        .toList();
    final remainingCount = remainingLessons.length;

    final countdown = PeriodCountdownInfo.evaluate(activeLessons, localNow);

    if (totalCount == 0 || remainingCount == 0) {
      return NextLessonStatus(
        phase: NextLessonPhase.completedForToday,
        targetLesson: null,
        headline: 'Mára vége az óráknak!',
        countdownLabel: 'Mára vége az óráknak!',
        remainingLessonsCount: 0,
        totalLessonsCount: totalCount,
        remainingFraction: 0.0,
      );
    }

    // 1. Check if currently between start and end of any lesson (start <= now < end)
    for (int i = 0; i < activeLessons.length; i++) {
      final lesson = activeLessons[i];
      final startLocal = lesson.start.toLocal();
      final endLocal = lesson.end.toLocal();
      if (!localNow.isBefore(startLocal) && localNow.isBefore(endLocal)) {
        final rawSubj = lesson.subject?.name ?? lesson.name;
        final subjName = prefs != null
            ? prefs.resolveSubjectName(rawSubj, lesson.subject?.uid)
            : rawSubj;
        final minsLeft = endLocal.difference(localNow).inMinutes.clamp(1, 999);
        final totalSecs = endLocal.difference(startLocal).inSeconds;
        final remSecs = endLocal.difference(localNow).inSeconds;
        final remFraction = countdown?.phase == PeriodCountdownPhase.ongoing
            ? countdown!.remainingFraction
            : (totalSecs > 0 ? (remSecs / totalSecs).clamp(0.0, 1.0) : 0.0);
        final nextUp = (i + 1 < activeLessons.length)
            ? activeLessons[i + 1]
            : null;
        return NextLessonStatus(
          phase: NextLessonPhase.ongoing,
          targetLesson: lesson,
          upcomingLesson: nextUp,
          headline: 'Folyamatban lévő óra: $subjName',
          countdownLabel: 'Még $minsLeft perc',
          remainingLessonsCount: remainingCount,
          totalLessonsCount: totalCount,
          remainingFraction: remFraction,
          remainingMinutes: minsLeft,
        );
      }
    }

    // 2. Check if before the very first lesson of today
    final firstLesson = activeLessons.first;
    final firstStartLocal = firstLesson.start.toLocal();
    if (localNow.isBefore(firstStartLocal)) {
      final diff = firstStartLocal.difference(localNow);
      final rawSubj = firstLesson.subject?.name ?? firstLesson.name;
      final subjName = prefs != null
          ? prefs.resolveSubjectName(rawSubj, firstLesson.subject?.uid)
          : rawSubj;
      final countdownStr = formatFirstLessonCountdown(diff);

      return NextLessonStatus(
        phase: diff <= const Duration(hours: 2)
            ? NextLessonPhase.beforeFirstWithinTwoHours
            : NextLessonPhase.beforeFirstFarAway,
        targetLesson: firstLesson,
        headline: subjName,
        countdownLabel: countdownStr,
        remainingLessonsCount: remainingCount,
        totalLessonsCount: totalCount,
        remainingFraction: countdown?.remainingFraction ?? 1.0,
      );
    }

    // Between lessons during the school day
    final nextLesson = remainingLessons.first;
    final nextStartLocal = nextLesson.start.toLocal();
    final minsUntilNext =
        nextStartLocal.difference(localNow).inMinutes.clamp(1, 999);
    final rawSubj = nextLesson.subject?.name ?? nextLesson.name;
    final subjName = prefs != null
        ? prefs.resolveSubjectName(rawSubj, nextLesson.subject?.uid)
        : rawSubj;

    return NextLessonStatus(
      phase: NextLessonPhase.betweenLessons,
      targetLesson: nextLesson,
      previousLesson: countdown?.previousLesson,
      headline: subjName,
      countdownLabel: 'Szünet • $minsUntilNext perc múlva kezdődik',
      remainingLessonsCount: remainingCount,
      totalLessonsCount: totalCount,
      remainingFraction: countdown?.remainingFraction ?? 0.0,
    );
  }
}

class HomeActivityItem {
  final DateTime sortDate;
  final Grade? grade;
  final Homework? homework;
  final Test? test;
  final MissingEquipmentItem? missingEquipment;

  HomeActivityItem.grade(Grade this.grade)
      : sortDate = grade.recordedAt,
        homework = null,
        test = null,
        missingEquipment = null;

  /// Homeworks are grouped and sorted on Főoldal strictly by their deadline
  /// (`HataridoDatuma` -> `dueDate`), so upcoming deadlines appear at the very
  /// top above "Ma", nearest deadline first.
  HomeActivityItem.homework(Homework this.homework)
      : sortDate = homework.dueDate,
        grade = null,
        test = null,
        missingEquipment = null;

  HomeActivityItem.test(Test this.test)
      : sortDate = test.date,
        grade = null,
        homework = null,
        missingEquipment = null;

  HomeActivityItem.missingEquipment(MissingEquipmentItem this.missingEquipment)
      : sortDate = missingEquipment.date,
        grade = null,
        homework = null,
        test = null;

  bool matchesFilter(ActivityFeedFilter filter) {
    switch (filter) {
      case ActivityFeedFilter.all:
        return true;
      case ActivityFeedFilter.grades:
        return grade != null;
      case ActivityFeedFilter.homeworks:
        return homework != null;
      case ActivityFeedFilter.tests:
        return test != null;
    }
  }

  String get uniqueKey {
    if (grade != null) return 'g-${grade!.uid}';
    if (homework != null) return 'hw-${homework!.uid}';
    if (missingEquipment != null) return 'eq-${missingEquipment!.uid}';
    return 't-${test!.uid}';
  }
}

/// Groups Főoldal feed items into calendar day buckets relative to [today].
///
/// Future-dated sections (upcoming exams & future homework deadlines) are
/// placed first above "Ma" ordered nearest-date-first; "Ma" and past dates
/// follow below in reverse chronological order.
List<({DateTime day, List<HomeActivityItem> items})> groupHomeActivityItemsByDay(
  List<HomeActivityItem> items,
  DateTime today,
) {
  final normalizedToday = DateUtils.dateOnly(today);
  final byDay = <DateTime, List<HomeActivityItem>>{};
  for (final item in items) {
    final day = DateUtils.dateOnly(item.sortDate.toLocal());
    byDay.putIfAbsent(day, () => <HomeActivityItem>[]).add(item);
  }

  final futureDays = <DateTime>[];
  final currentAndPastDays = <DateTime>[];
  for (final day in byDay.keys) {
    if (day.isAfter(normalizedToday)) {
      futureDays.add(day);
    } else {
      currentAndPastDays.add(day);
    }
  }

  futureDays.sort((a, b) => a.compareTo(b));
  currentAndPastDays.sort((a, b) => b.compareTo(a));

  final groups = <({DateTime day, List<HomeActivityItem> items})>[];
  for (final day in futureDays) {
    final dayItems = byDay[day]!
      ..sort((a, b) {
        final aLesson = a.test?.lessonNumber;
        final bLesson = b.test?.lessonNumber;
        if (aLesson != null && bLesson != null) {
          final cmp = aLesson.compareTo(bLesson);
          if (cmp != 0) return cmp;
        }
        return a.sortDate.compareTo(b.sortDate);
      });
    groups.add((day: day, items: dayItems));
  }
  for (final day in currentAndPastDays) {
    final dayItems = byDay[day]!
      ..sort((a, b) => b.sortDate.compareTo(a.sortDate));
    groups.add((day: day, items: dayItems));
  }
  return groups;
}

class _KeepAliveTabWrapper extends StatefulWidget {
  final Widget child;

  const _KeepAliveTabWrapper({super.key, required this.child});

  @override
  State<_KeepAliveTabWrapper> createState() => _KeepAliveTabWrapperState();
}

class _KeepAliveTabWrapperState extends State<_KeepAliveTabWrapper>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class _PreClassCountdownBanner extends StatefulWidget {
  final DateTime targetStartLocal;
  final String Function(String) textTransform;
  final VoidCallback? onReachedStart;
  final DateTime Function()? clock;

  const _PreClassCountdownBanner({
    required this.targetStartLocal,
    required this.textTransform,
    this.onReachedStart,
    this.clock,
  });

  @override
  State<_PreClassCountdownBanner> createState() =>
      _PreClassCountdownBannerState();
}

class _PreClassCountdownBannerState extends State<_PreClassCountdownBanner>
    with WidgetsBindingObserver {
  Timer? _timer;
  Duration _remaining = Duration.zero;
  AppLifecycleState? _lifecycleState;
  bool _notifiedStart = false;

  @override
  void initState() {
    super.initState();
    _lifecycleState = WidgetsBinding.instance.lifecycleState;
    WidgetsBinding.instance.addObserver(this);
    TintaLiquidGlassManager.appForeground.addListener(_syncActiveControllers);
    _refreshRemaining(notifyParent: false);
  }

  void _syncActiveControllers() {
    if (!mounted) return;
    final appActive = (_lifecycleState == null ||
            _lifecycleState == AppLifecycleState.resumed) &&
        TintaLiquidGlassManager.isAppForeground;
    final shouldRun = appActive && _remaining > Duration.zero;

    if (shouldRun) {
      _timer ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        _refreshRemaining(notifyParent: true);
      });
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  void _refreshRemaining({required bool notifyParent}) {
    final now = widget.clock?.call() ?? DateTime.now();
    final diff = widget.targetStartLocal.difference(now);
    final clamped = diff.isNegative ? Duration.zero : diff;
    if (notifyParent && mounted) {
      setState(() => _remaining = clamped);
    } else {
      _remaining = clamped;
    }
    if (clamped <= Duration.zero) {
      _timer?.cancel();
      _timer = null;
      if (notifyParent && !_notifiedStart) {
        _notifiedStart = true;
        widget.onReachedStart?.call();
      }
    } else {
      _notifiedStart = false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncActiveControllers();
  }

  @override
  void didUpdateWidget(covariant _PreClassCountdownBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.targetStartLocal != widget.targetStartLocal) {
      _notifiedStart = false;
      _refreshRemaining(notifyParent: false);
    }
    _syncActiveControllers();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    if (state == AppLifecycleState.resumed) {
      _refreshRemaining(notifyParent: true);
    }
    _syncActiveControllers();
  }

  @override
  void dispose() {
    TintaLiquidGlassManager.appForeground.removeListener(_syncActiveControllers);
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final accent = scheme.primary;
    final remainingLabel = widget.textTransform(
      NextLessonStatus.formatFirstLessonCountdown(_remaining),
    );
    const windowSecs = 7200.0; // 2-hour morning pre-class progress horizon.
    final progress = _remaining <= Duration.zero
        ? 1.0
        : (1.0 - (_remaining.inSeconds / windowSecs)).clamp(0.08, 1.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          remainingLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelMedium?.copyWith(
            color: accent,
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            key: const ValueKey<String>('home-preclass-countdown-progress'),
            value: progress,
            minHeight: 7.5,
            backgroundColor:
                scheme.onSurface.withValues(alpha: isDark ? 0.12 : 0.10),
            valueColor: AlwaysStoppedAnimation<Color>(accent),
          ),
        ),
      ],
    );
  }
}

/// Main authenticated shell for Tinta Napló with:
/// 1. Dynamic time-based Hungarian greeting + sleek top-right `CircleAvatar`
///    action in the AppBar (opening the streamlined Profile & Settings sheet).
/// 2. Android predictive back / `PopScope` handling: pressing back on Jegyek,
///    Órarend, or Továbbiak returns to Főoldal (tab index 0).
/// 3. 'Következő óra' (Next Lesson) live hero card with local DateTime state machine.
/// 4. Minimalist Icon-Only Floating Dock with fluid sliding pill indicator.
class HomeScreen extends StatefulWidget {
  final StoredSession initialSession;
  final DashboardData? initialCachedData;
  final SchoolYearSchedule? initialSchoolYearSchedule;
  final Set<String>? initialDismissedUnexcusedIds;
  final bool? initialWrappedBannerDismissed;
  final KretaClient kretaClient;
  final UserProfilePrefs prefs;
  final ValueChanged<UserProfilePrefs> onPrefsChanged;
  final VoidCallback onLogout;
  final Future<StoredSession?> Function()? onReauthenticate;
  final DateTime Function()? clock;
  final int initialTabIndex;
  final ValueChanged<int>? onTabChanged;

  const HomeScreen({
    super.key,
    required this.initialSession,
    this.initialCachedData,
    this.initialSchoolYearSchedule,
    this.initialDismissedUnexcusedIds,
    this.initialWrappedBannerDismissed,
    required this.kretaClient,
    required this.prefs,
    required this.onPrefsChanged,
    required this.onLogout,
    this.onReauthenticate,
    this.clock,
    this.initialTabIndex = 0,
    this.onTabChanged,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with WidgetsBindingObserver, RouteAware {
  late List<BottomNavDestination> _lastSyncedNavDestinations =
      List<BottomNavDestination>.from(widget.prefs.bottomNavDestinations);
  late int _selectedIndex = widget.initialTabIndex
      .clamp(0, math.max(0, _lastSyncedNavDestinations.length - 1));
  late final ValueNotifier<int> _selectedIndexNotifier =
      ValueNotifier<int>(_selectedIndex);
  late BottomNavDestination _activeDestination =
      _lastSyncedNavDestinations[_selectedIndex];
  late final PageController _tabPageController =
      PageController(initialPage: _selectedIndex);
  final GlobalKey _tabStackHostKey = GlobalKey(debugLabel: 'tab-stack-host');
  bool _isProgrammaticTabSwitch = false;
  int? _programmaticTargetTabIndex;
  Timer? _dockLongPressTimer;
  int? _dockLongPressPointer;
  Offset? _dockLongPressDownPos;
  int _mainTabAnimEpoch = 0;
  final int _tabSwitchEpoch = 0;
  bool _homeInitialEntrancePlayed = false;
  bool _homeEntranceActive = false;
  ActivityFeedFilter _feedFilter = ActivityFeedFilter.all;
  bool _mainTabSwipeActive = false;
  bool _backdropScrollMotionActive = false;
  final ValueNotifier<bool> _homeRoutePaused = ValueNotifier<bool>(false);
  final ValueNotifier<int> _homeRouteResumeEpoch = ValueNotifier<int>(0);
  final ValueNotifier<double> _topScrimOpacityNotifier = ValueNotifier<double>(0.0);
  final ValueNotifier<double> _homeScrollOffsetNotifier = ValueNotifier<double>(0.0);
  final Map<int, double> _tabScrollOffsets = <int, double>{};
  ModalRoute<void>? _subscribedRoute;
  bool _isImmersiveWeeklyMode = false;

  void _updateTabScrollOffset(int tabIdx, double pixels) {
    final clampedPx = pixels <= 0.0 ? 0.0 : pixels;
    _tabScrollOffsets[tabIdx] = clampedPx;
    if (tabIdx == _homeTabIndex &&
        ((_homeScrollOffsetNotifier.value - pixels).abs() > 0.05 ||
            (pixels == 0.0 && _homeScrollOffsetNotifier.value != 0.0))) {
      _homeScrollOffsetNotifier.value = pixels;
    }
    if (tabIdx == _selectedIndex) {
      _syncTopScrimOpacityForTab(tabIdx);
    }
  }

  void _syncTopScrimOpacityForTab(int tabIdx) {
    final px = _tabScrollOffsets[tabIdx] ?? 0.0;
    final next = px <= 0.0 ? 0.0 : (px / 28.0).clamp(0.0, 1.0);
    final prev = _topScrimOpacityNotifier.value;
    final snapped = (next <= 0.001 && prev > 0.0) ||
        (next >= 0.999 && prev < 1.0);
    if (snapped || (prev - next).abs() > 0.025) {
      _topScrimOpacityNotifier.value =
          next <= 0.001 ? 0.0 : (next >= 0.999 ? 1.0 : next);
    }
  }

  void _setMainTabSwipeActive(bool active) {
    if (_mainTabSwipeActive == active) return;
    _mainTabSwipeActive = active;
    if (active) {
      TintaLiquidGlassManager.beginHorizontalSwipe();
    } else {
      TintaLiquidGlassManager.endHorizontalSwipe();
    }
  }

  void _setBackdropScrollMotionActive(bool active) {
    if (_backdropScrollMotionActive == active) return;
    _backdropScrollMotionActive = active;
    if (active) {
      TintaLiquidGlassManager.beginBackdropMotion();
    } else {
      TintaLiquidGlassManager.endBackdropMotion();
    }
  }

  void _cancelDockLongPress() {
    _dockLongPressTimer?.cancel();
    _dockLongPressTimer = null;
    _dockLongPressPointer = null;
    _dockLongPressDownPos = null;
  }

  void _pauseBackgroundWorkForExit() {
    _cancelDockLongPress();
    _setMainTabSwipeActive(false);
    _setBackdropScrollMotionActive(false);
    _countdownTimer?.cancel();
    _countdownTimer = null;
    TintaLiquidGlassManager.setAppForeground(false);
  }

  late StoredSession _session;
  DashboardData? _data;
  StoredSession? _realSessionBackup;
  DashboardData? _realDataBackup;
  bool _lastDemoModeActive = false;
  SettingsProvider? _settingsProvider;
  bool _isLoading = true;
  bool _isRefreshing = false;
  bool _isReauthenticating = false;
  int _dashboardLoadEpoch = 0;
  int _commuteSyncEpoch = 0;
  String? _error;
  Timer? _countdownTimer;
  final ValueNotifier<int> _countdownTick = ValueNotifier<int>(0);
  final ValueNotifier<int> _commuteTick = ValueNotifier<int>(0);
  bool? _lastCommuteWindow;
  bool? _lastTickedCommuteWindow;
  int? _lastCommuteMinuteBucket;
  DateTime _lastCommuteSyncAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _hasInitialCommuteSynced = false;
  bool _hasPushedWearProfileMetadata = false;
  String? _lastWearDashboardDigest;
  Set<String> _fallbackCompletedHomeworkIds = <String>{};
  Set<String> _dismissedUnexcusedOmissionIds = <String>{};
  bool _dismissedUnexcusedLoaded = false;
  int _funFactEpoch = 0;
  bool _funFactsPreloadStarted = false;
  String? _lastFinishTimeLabel;
  static const Duration _resumeSilentRefreshDebounce = Duration(seconds: 60);
  NotificationDeepLinkPayload? _deferredNotificationDeepLink;
  SchoolYearSchedule? _schoolYearSchedule;
  DateTime? _lastDashboardNetworkSyncAt;
  bool _isNetworkDashboardSyncInFlight = false;
  bool _wrappedBannerDismissed = false;
  bool _wrappedBannerLoaded = false;
  bool _monthlyPromptChecked = false;

  final DateFormat _timeFormat = DateFormat('HH:mm');

  DateTime _now() => widget.clock?.call() ?? DateTime.now();

  void _ensureFunFactsLoadedIfNeeded() {
    if (GreetingUtils.hasFunFactsLoaded || _funFactsPreloadStarted) return;
    _funFactsPreloadStarted = true;
    unawaited(
      GreetingUtils.ensureFunFactsLoaded().then((facts) {
        if (mounted && facts.isNotEmpty) {
          setState(() => _funFactEpoch++);
        }
      }),
    );
  }

  Future<String> _cycleFunFact() async {
    HapticFeedback.selectionClick();
    if (!GreetingUtils.hasFunFactsLoaded) {
      await GreetingUtils.ensureFunFactsLoaded();
    }
    final nextFact = GreetingUtils.pickFunFact(forceRefresh: true) ?? '';
    if (mounted) {
      setState(() => _funFactEpoch++);
    }
    return nextFact;
  }

  Future<void> _openFunFactPopup(
    UserProfilePrefs activePrefs,
    String initialFact,
  ) async {
    HapticFeedback.lightImpact();
    if (!GreetingUtils.hasFunFactsLoaded) {
      await GreetingUtils.ensureFunFactsLoaded();
    }
    if (!mounted) return;
    final resolvedInitial = initialFact.trim().isNotEmpty
        ? initialFact
        : (GreetingUtils.pickFunFact() ?? '');
    if (resolvedInitial.isEmpty) return;
    TintaLiquidGlassManager.pushModalOverlay();
    try {
      await showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel:
            MaterialLocalizations.of(context).modalBarrierDismissLabel,
        barrierColor: Colors.black54,
        transitionDuration: const Duration(milliseconds: 240),
        pageBuilder: (dialogContext, _, _) => _FunFactMinimalistDialog(
          initialFact: resolvedInitial,
          prefs: activePrefs,
          onNextFact: _cycleFunFact,
        ),
        transitionBuilder: (dialogContext, animation, _, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.92, end: 1.0).animate(curved),
              child: child,
            ),
          );
        },
      );
    } finally {
      TintaLiquidGlassManager.popModalOverlay();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lastDemoModeActive = widget.prefs.demoModeEnabled;
    final initialState = WidgetsBinding.instance.lifecycleState;
    TintaLiquidGlassManager.setAppForeground(
      initialState == null || initialState == AppLifecycleState.resumed,
    );
    if (!DemoDataService.isDemoSession(widget.initialSession)) {
      _realSessionBackup = widget.initialSession;
    }
    if (widget.initialCachedData != null &&
        !DemoDataService.isDemoSession(widget.initialCachedData!.activeSession)) {
      _realDataBackup = widget.initialCachedData;
    }
    if (_lastDemoModeActive) {
      _session = DemoDataService.instance.buildDemoSession(
        nowOverride: widget.clock?.call(),
      );
      _data = DemoDataService.instance.buildDashboardData(
        nowOverride: widget.clock?.call(),
      );
    } else {
      _session = widget.initialSession;
      _data = widget.initialCachedData;
    }
    _isLoading = _data == null;
    if (_data != null) {
      // Cached or demo data is already mounted cleanly; never replay entrance
      // opacity fades on background sync completion after splash exit.
      _homeInitialEntrancePlayed = true;
      _homeEntranceActive = false;
    }
    TokenStorageService.sessionNotifier.addListener(_onGlobalSessionChanged);
    DemoDataService.instance.revision.addListener(_onDemoRevisionChanged);
    if (isAndroidPlatform || isIOSPlatform) {
      HomeWidgetSyncService.instance.openTimetableSignal
          .addListener(_onOpenTimetableSignal);
      HomeWidgetSyncService.instance.openHomeworkSignal
          .addListener(_onOpenHomeworkSignal);
    }
    if (isAndroidPlatform || isIOSPlatform) {
      KretaNotificationService.instance.initializeDeepLinkListener();
    }
    KretaNotificationService.instance.deepLinkNotifier
        .addListener(_onNotificationDeepLinkChanged);
    KretaNotificationService.instance.backgroundFetchRequested
        .addListener(_onBackgroundFetchRequested);
    _hydrateFallbackCompletedHomeworkIds();
    if (widget.initialDismissedUnexcusedIds != null) {
      _dismissedUnexcusedOmissionIds =
          Set<String>.from(widget.initialDismissedUnexcusedIds!);
      _dismissedUnexcusedLoaded = true;
    } else {
      _loadDismissedUnexcusedOmissionIds();
    }
    if (widget.initialWrappedBannerDismissed != null) {
      _wrappedBannerDismissed = widget.initialWrappedBannerDismissed!;
      _wrappedBannerLoaded = true;
    } else {
      _loadWrappedBannerDismissState();
    }
    _initSchoolYearSchedule();
    if (_data != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (!_activePrefs.demoModeEnabled) {
          AppProvidersScope.maybeOf(context)
              ?.settings
              .ingestGrades(_data!.allGrades);
        }
        if (_activePrefs.surpriseGradesEnabled) {
          final acctKey = TokenStorageService.accountKeyForSession(_session);
          if (_data!.allGrades.isNotEmpty) {
            unawaited(
              SurpriseGradeTracker.instance.seedBaselineIfNeeded(
                acctKey,
                _data!.allGrades,
              ),
            );
          } else {
            unawaited(SurpriseGradeTracker.instance.ensureLoaded(acctKey));
          }
        }
        if (!_hasInitialCommuteSynced) {
          _maybeSyncCommuteOnTick(forceWindowCheck: true);
        }
        _syncHomeWidgetsFromDashboard(_data!);
      });
    } else if (_activePrefs.surpriseGradesEnabled) {
      unawaited(
        SurpriseGradeTracker.instance.ensureLoaded(
          TokenStorageService.accountKeyForSession(_session),
        ),
      );
    }
    _loadDashboard(silentIfCached: true);
    if (_activePrefs.greetingSubtitleMode == GreetingSubtitleMode.funFacts) {
      _ensureFunFactsLoadedIfNeeded();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        if (!isIOSPlatform) {
          GitHubUpdaterService.checkForUpdates(context, manual: false);
        }
        unawaited(_checkPendingOpenTimetableTab());
        unawaited(_checkPendingNotificationDeepLink());
        unawaited(_maybeShowFirstOfMonthRecapPrompt());
      }
    });
    _startCountdownTimer();
  }

  void _initSchoolYearSchedule() {
    if (widget.initialSchoolYearSchedule != null) {
      _schoolYearSchedule = widget.initialSchoolYearSchedule;
      return;
    }
    final now = _now();
    _schoolYearSchedule = SchoolYearScheduleService.buildNationalHungarianSchedule(
      SchoolYearScheduleService.resolveSchoolYearStart(now),
    );
    unawaited(() async {
      try {
        final loaded = await SchoolYearScheduleService.instance
            .loadCachedOrFallback(
              student: _data?.student,
              instituteCode: _session.instituteCode,
              nowOverride: now,
            );
        if (mounted) {
          setState(() => _schoolYearSchedule = loaded);
        }
      } catch (_) {}
    }());
  }

  void _openSchoolYearScheduleScreen(UserProfilePrefs activePrefs) {
    Navigator.of(context).push(
      SmoothSharedAxisRoute(
        page: SchoolYearScheduleScreen(
          student: _data?.student,
          instituteCode: _session.instituteCode,
          prefs: activePrefs,
          clock: widget.clock,
        ),
      ),
    );
  }

  void _startCountdownTimer() {
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      _maybeSyncCommuteOnTick();
      if (_selectedIndex == 0 && (_data?.todaysLessons.isNotEmpty ?? false)) {
        _countdownTick.value++;
        if (_activePrefs.greetingSubtitleMode ==
                GreetingSubtitleMode.finishTime &&
            !_activePrefs.minimalistModeEnabled) {
          final nextLabel = GreetingUtils.buildFinishTimeSubtitle(
            _data?.todaysLessons ?? const <Lesson>[],
            _now(),
            hasLoadedData: _data != null,
          );
          if (_lastFinishTimeLabel != null &&
              nextLabel != _lastFinishTimeLabel) {
            setState(() => _lastFinishTimeLabel = nextLabel);
          } else {
            _lastFinishTimeLabel ??= nextLabel;
          }
        }
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != _subscribedRoute) {
      if (_subscribedRoute != null) {
        appRouteObserver.unsubscribe(this);
      }
      _subscribedRoute = route;
      if (route != null) {
        appRouteObserver.subscribe(this, route);
      }
    }
    _homeRoutePaused.value = !(route?.isCurrent ?? true);
    final nextSettings = AppProvidersScope.maybeOf(context)?.settings;
    if (_settingsProvider != nextSettings) {
      _settingsProvider?.removeListener(_onSettingsChangedForDemo);
      _settingsProvider = nextSettings;
      _settingsProvider?.addListener(_onSettingsChangedForDemo);
    }
  }

  @override
  void didPushNext() {
    _homeRoutePaused.value = true;
    _cancelDockLongPress();
    _setMainTabSwipeActive(false);
    _setBackdropScrollMotionActive(false);
    _countdownTimer?.cancel();
    _countdownTimer = null;
  }

  @override
  void didPopNext() {
    _homeRoutePaused.value = false;
    _homeRouteResumeEpoch.value++;
    TintaLiquidGlassManager.forceGlassRebindAndResume();
    if (mounted &&
        (_countdownTimer == null || !(_countdownTimer?.isActive ?? false))) {
      _startCountdownTimer();
    }
  }

  void _onSettingsChangedForDemo() {
    if (!mounted) return;
    final enabled = _activePrefs.demoModeEnabled;
    if (enabled != _lastDemoModeActive) {
      _applyDemoModeTransition(enabled);
    }
  }

  void _onGlobalSessionChanged() {
    if (!mounted || _activePrefs.demoModeEnabled) return;
    final next = TokenStorageService.sessionNotifier.value;
    if (next == null) return;
    if (TokenStorageService.accountKeyForSession(next) !=
        TokenStorageService.accountKeyForSession(_session)) {
      return;
    }
    if (next.accessToken != _session.accessToken ||
        next.refreshToken != _session.refreshToken) {
      setState(() => _session = next);
    }
  }

  void _onDemoRevisionChanged() {
    if (!mounted || !_activePrefs.demoModeEnabled) return;
    final nextData = DemoDataService.instance.buildDashboardData(
      nowOverride: widget.clock?.call(),
    );
    setState(() {
      _session = nextData.activeSession;
      _data = nextData;
      _messagesOverride = null;
      _isLoading = false;
      _error = null;
    });
    _loadDismissedUnexcusedOmissionIds();
    _syncHomeWidgetsFromDashboard(nextData, forceUpcomingRefresh: true);
  }

  void _applyDemoModeTransition(bool enabled) {
    if (isAndroidPlatform) {
      HomeWidgetSyncService.instance.clearMemoryCache();
    }
    if (enabled) {
      if (!DemoDataService.isDemoSession(_session)) {
        _realSessionBackup = _session;
      }
      if (_data != null &&
          !DemoDataService.isDemoSession(_data!.activeSession)) {
        _realDataBackup = _data;
      }
      final demoData = DemoDataService.instance.buildDashboardData(
        nowOverride: widget.clock?.call(),
      );
      setState(() {
        _lastDemoModeActive = true;
        _session = demoData.activeSession;
        _data = demoData;
        _messagesOverride = null;
        _isLoading = false;
        _error = null;
      });
      _syncHomeWidgetsFromDashboard(demoData, forceUpcomingRefresh: true);
    } else {
      final restoredSession = _realSessionBackup ?? widget.initialSession;
      final restoredData = _realDataBackup;
      setState(() {
        _lastDemoModeActive = false;
        _session = restoredSession;
        _data = restoredData;
        _messagesOverride = null;
        _isLoading = restoredData == null;
        _error = null;
      });
      if (restoredData != null) {
        _syncHomeWidgetsFromDashboard(restoredData, forceUpcomingRefresh: true);
      }
      unawaited(_loadDashboard(silentIfCached: true));
    }
  }

  Future<void> _loadWrappedBannerDismissState() async {
    final period = TintaWrappedService.activeAutoBannerPeriod(_now());
    if (period == null) {
      _wrappedBannerLoaded = true;
      return;
    }
    final dismissed = await TintaWrappedService.isBannerDismissed(
      period: period,
      now: _now(),
      accountKey: TokenStorageService.accountKeyForSession(_session),
    );
    if (!mounted) return;
    final changed = dismissed != _wrappedBannerDismissed || !_wrappedBannerLoaded;
    if (changed) {
      setState(() {
        _wrappedBannerDismissed = dismissed;
        _wrappedBannerLoaded = true;
      });
    }
  }

  Future<void> _maybeShowFirstOfMonthRecapPrompt() async {
    if (_monthlyPromptChecked || !mounted) return;
    _monthlyPromptChecked = true;
    final now = _now();
    final acctKey = TokenStorageService.accountKeyForSession(_session);
    final shouldPrompt = await TintaWrappedService.shouldAutoPromptMonthlyRecap(
      now: now,
      accountKey: acctKey,
    );
    if (!shouldPrompt || !mounted) return;
    await TintaWrappedService.markMonthlyRecapViewed(
      now: now,
      accountKey: acctKey,
    );
    if (!mounted) return;
    final prev = TintaWrappedService.previousCalendarMonthWindow(now);
    final activePrefs = _activePrefs;
    final uwuOn = activePrefs.uwuModeEnabled;
    final shouldOpen = await showFloatingGlassSheet<bool>(
      context: context,
      prefs: activePrefs,
      builder: (sheetCtx) {
        final theme = Theme.of(sheetCtx);
        final scheme = theme.colorScheme;
        final isDark = theme.brightness == Brightness.dark;
        var handled = false;
        void dismissRecap() {
          if (handled) return;
          handled = true;
          Navigator.of(sheetCtx, rootNavigator: true).pop(false);
        }

        void launchRecap() {
          if (handled) return;
          handled = true;
          Navigator.of(sheetCtx, rootNavigator: true).pop(true);
        }

        final useNativeIosLaunchBtn =
            isIOSPlatform && NativeIosLiquidGlassSurface.shouldUseNativeView;

        return Align(
          alignment: Alignment.bottomCenter,
          heightFactor: 1.0,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: FrostedBottomSheetSurface(
              key: const ValueKey<String>('monthly-recap-auto-prompt-sheet'),
              prefs: activePrefs,
              showDragHandle: true,
              padding: const EdgeInsets.fromLTRB(22, 6, 22, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              scheme.primary,
                              const Color(0xFFA855F7),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(15),
                        ),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 28,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              uwuLabel('Havi Összefoglaló', enabled: uwuOn),
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w900,
                                fontSize: 18,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              uwuLabel(prev.displayLabel, enabled: uwuOn),
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      PopupTopCloseButton(
                        onTap: dismissRecap,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    uwuLabel(
                      'Nézd meg, milyen volt az előző hónapod!',
                      enabled: uwuOn,
                    ),
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    uwuLabel(
                      'Összegyűjtöttük a múlt havi jegyeidet, számonkéréseidet, átlagtrendedet és jelenlétedet egy interaktív sztoriban.',
                      enabled: uwuOn,
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurface.withValues(alpha: 0.72),
                      height: 1.38,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: TextButton(
                          onPressed: dismissRecap,
                          child: Text(
                            uwuLabel('Később', enabled: uwuOn),
                            style: TextStyle(
                              color: scheme.onSurface.withValues(alpha: 0.72),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: useNativeIosLaunchBtn
                            ? NativeIosGlassButton(
                                key: const ValueKey<String>(
                                  'monthly-recap-auto-prompt-launch-btn',
                                ),
                                onTap: launchRecap,
                                title: uwuLabel('Megnyitás', enabled: uwuOn),
                                sfSymbol: 'play.fill',
                                shape: NativeIosGlassButtonShape.capsule,
                                height: 44,
                                tintColor: scheme.primary,
                                foregroundColor:
                                    isDark ? Colors.white : scheme.primary,
                                fontSize: 14,
                                iconSize: 15,
                              )
                            : RealGlassActionButton(
                                prefs: activePrefs,
                                buttonKey: const ValueKey<String>(
                                  'monthly-recap-auto-prompt-launch-btn',
                                ),
                                expandWidth: true,
                                borderRadius: 16,
                                tintColor: scheme.primary,
                                onTap: launchRecap,
                                fallback: FilledButton.icon(
                                  key: const ValueKey<String>(
                                    'monthly-recap-auto-prompt-launch-btn',
                                  ),
                                  onPressed: launchRecap,
                                  icon: const Icon(
                                    Icons.play_arrow_rounded,
                                    size: 20,
                                  ),
                                  label: Text(
                                    uwuLabel('Megnyitás', enabled: uwuOn),
                                  ),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.play_arrow_rounded,
                                      size: 20,
                                      color: isDark
                                          ? Colors.white
                                          : scheme.primary,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      uwuLabel('Megnyitás', enabled: uwuOn),
                                      style: TextStyle(
                                        color: isDark
                                            ? Colors.white
                                            : scheme.primary,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (shouldOpen == true && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _openTintaWrapped(TintaWrappedPeriod.monthly);
      });
    }
  }

  void _openTintaWrapped(TintaWrappedPeriod period) {
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    final activePrefs = _activePrefs;
    final acctKey = TokenStorageService.accountKeyForSession(_session);
    final completedHwIds = context
            .getInheritedWidgetOfExactType<AppProvidersScope>()
            ?.settings
            .completedHomeworkIds ??
        _fallbackCompletedHomeworkIds;
    if (period == TintaWrappedPeriod.monthly) {
      unawaited(
        TintaWrappedService.markMonthlyRecapViewed(
          now: _now(),
          accountKey: acctKey,
        ),
      );
    }
    final stats = TintaWrappedService.computeStats(
      period: period,
      data: _data,
      prefs: activePrefs,
      accountKey: acctKey,
      nowOverride: _now(),
      allowFallbackMockIfEmpty: activePrefs.demoModeEnabled ||
          (period == TintaWrappedPeriod.monthly &&
              activePrefs.devMonthlyRecapSimulated),
      completedHomeworkIds: completedHwIds,
    );
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => TintaWrappedScreen(
          stats: stats,
          prefs: activePrefs,
        ),
      ),
    );
  }

  void _onOpenTimetableSignal() {
    if (!mounted) return;
    _openTimetableFromNative();
  }

  void _onOpenHomeworkSignal() {
    if (!mounted) return;
    _openHomeworkFromNative();
  }

  Future<void> _checkPendingOpenTimetableTab() async {
    if (!isAndroidPlatform) return;
    try {
      final openTimetable =
          await HomeWidgetSyncService.instance.consumePendingOpenTimetableTab();
      if (openTimetable && mounted) {
        _openTimetableFromNative();
        return;
      }
      final openHomework =
          await HomeWidgetSyncService.instance.consumePendingOpenHomeworkTab();
      if (openHomework && mounted) {
        _openHomeworkFromNative();
      }
    } catch (_) {}
  }

  void _openTimetableFromNative() {
    Navigator.of(context).popUntil((route) => route.isFirst);
    _selectDestination(BottomNavDestination.timetable);
  }

  void _openHomeworkFromNative() {
    Navigator.of(context).popUntil((route) => route.isFirst);
    if (_selectDestination(BottomNavDestination.homeworks)) {
      return;
    }
    _selectBottomTab(0);
    _selectFeedFilter(ActivityFeedFilter.homeworks);
  }

  void _onNotificationDeepLinkChanged() {
    if (!mounted) return;
    final payload = KretaNotificationService.instance.deepLinkNotifier.value;
    if (payload == null) return;
    KretaNotificationService.instance.clearPendingDeepLink();
    _handleNotificationDeepLink(payload);
  }

  Future<void> _checkPendingNotificationDeepLink() async {
    final live = KretaNotificationService.instance.deepLinkNotifier.value;
    if (live != null && mounted) {
      KretaNotificationService.instance.clearPendingDeepLink();
      _handleNotificationDeepLink(live);
      return;
    }
    if (!isAndroidPlatform && !isIOSPlatform) return;
    try {
      final pending = await KretaNotificationService.instance
          .consumePendingNotificationPayload();
      if (pending != null && mounted) {
        KretaNotificationService.instance.clearPendingDeepLink();
        _handleNotificationDeepLink(pending);
      }
    } catch (_) {}
  }

  void _onBackgroundFetchRequested() {
    if (!mounted || _activePrefs.demoModeEnabled) return;
    if (TokenStorageService.reauthRequiredNotifier.value != null) return;
    unawaited(_loadDashboard(silentIfCached: true));
  }

  Grade? _findGradeByNotificationPayload(
    List<Grade> grades,
    NotificationDeepLinkPayload payload,
  ) {
    final target = payload.id.trim();
    if (target.isNotEmpty) {
      for (final g in grades) {
        if (g.uid.trim() == target) return g;
      }
      for (final g in grades) {
        final dartComposite =
            '${g.subject.uid}_${g.recordDate.toUtc().toIso8601String()}_${g.numericValue ?? g.strValue}_${g.topic ?? ''}';
        if (dartComposite == target) return g;
        final gradeText = g.numericValue?.toString() ??
            (g.shortStrValue?.trim().isNotEmpty == true
                ? g.shortStrValue!.trim()
                : g.strValue);
        final androidFallback =
            '${g.subject.name}_${g.recordedAt.toUtc().toIso8601String()}_$gradeText';
        if (androidFallback == target) return g;
      }
    }
    final extra = payload.extra;
    if (extra.isNotEmpty) {
      final subjName =
          (extra['subject'] ?? '').toString().trim().toLowerCase();
      final subjUid = (extra['subjectUid'] ?? '').toString().trim();
      final numRaw = extra['numericValue'];
      final numVal = numRaw is num ? numRaw.toInt() : int.tryParse('$numRaw');
      final recordedAt =
          DateTime.tryParse((extra['recordedAt'] ?? '').toString());
      for (final g in grades) {
        final subjectMatches = (subjUid.isNotEmpty && g.subject.uid == subjUid) ||
            (subjName.isNotEmpty &&
                g.subject.name.trim().toLowerCase() == subjName);
        if (!subjectMatches) continue;
        if (numVal != null && g.numericValue != numVal) continue;
        if (recordedAt != null &&
            g.recordedAt.difference(recordedAt).abs() <=
                const Duration(minutes: 10)) {
          return g;
        }
        if (payload.date.isNotEmpty) {
          final gDay = DateFormat('yyyy-MM-dd').format(g.recordedAt.toLocal());
          if (gDay == payload.date) return g;
        }
      }
    }
    return null;
  }

  Grade? _buildFallbackGradeFromPayload(NotificationDeepLinkPayload payload) {
    final extra = payload.extra;
    if (extra.isEmpty) return null;
    final subject = (extra['subject'] ?? '').toString().trim();
    if (subject.isEmpty) return null;
    final subjectUid = (extra['subjectUid'] ?? 'notif_subj').toString().trim();
    final numRaw = extra['numericValue'];
    final numVal = numRaw is num ? numRaw.toInt() : int.tryParse('$numRaw');
    final strVal =
        (extra['strValue'] ?? (numVal != null ? '$numVal' : '')).toString();
    final weightRaw = extra['weight'];
    final weightVal =
        weightRaw is num ? weightRaw.toInt() : (int.tryParse('$weightRaw') ?? 100);
    final topic = (extra['topic'] ?? '').toString().trim();
    final teacher = (extra['teacher'] ?? '').toString().trim();
    final parsedDate = DateTime.tryParse((extra['recordedAt'] ?? '').toString()) ??
        DateTime.tryParse(payload.date) ??
        _now();
    return Grade(
      uid: payload.id.isNotEmpty
          ? payload.id
          : 'notif_grade_${parsedDate.millisecondsSinceEpoch}',
      recordDate: parsedDate,
      creationDate: parsedDate,
      topic: topic.isEmpty ? null : topic,
      strValue: strVal,
      shortStrValue: numVal != null ? '$numVal' : strVal,
      numericValue: numVal,
      weightPercentage: weightVal,
      teacher: teacher,
      classGroup: UidObj(uid: ''),
      sortIndex: 0,
      valueType: NameUidDesc.EMPTY,
      subject: Subject(
        uid: subjectUid.isEmpty ? 'notif_subj' : subjectUid,
        name: subject,
        category: NameUidDesc.EMPTY,
        sortIndex: 0,
      ),
      type: NameUidDesc(
        uid: 'evkozi_jegy_ertekeles',
        name: 'evkozi_jegy_ertekeles',
        description: 'Évközi jegy/értékelés',
      ),
    );
  }

  Test? _findTestByNotificationId(List<Test> tests, String rawId) {
    final target = rawId.trim();
    if (target.isEmpty) return null;
    for (final t in tests) {
      if (t.uid.trim() == target) return t;
    }
    for (final t in tests) {
      final composite =
          '${t.subject.uid}_${t.date.toUtc().toIso8601String()}_${t.theme ?? ''}';
      if (composite == target) return t;
    }
    return null;
  }

  Homework? _findHomeworkByNotificationId(List<Homework> hws, String rawId) {
    final target = rawId.trim();
    if (target.isEmpty) return null;
    for (final h in hws) {
      if (h.uid.trim() == target) return h;
    }
    for (final h in hws) {
      final composite =
          '${h.subject.uid}_${h.dueDate.toUtc().toIso8601String()}_${h.description.hashCode}';
      if (composite == target) return h;
    }
    return null;
  }

  void _handleNotificationDeepLink(
    NotificationDeepLinkPayload payload, {
    bool fromFreshSync = false,
  }) {
    if (!mounted) return;
    final data = _data;
    if (data == null && payload.type != 'timetable' && payload.type != 'message') {
      _deferredNotificationDeepLink = payload;
      if (!fromFreshSync) {
        unawaited(_loadDashboard(silentIfCached: true));
      }
      return;
    }
    Navigator.of(context).popUntil((route) => route.isFirst);

    switch (payload.type) {
      case 'grade':
        _selectDestination(BottomNavDestination.grades);
        final grades = data?.allGrades ?? const <Grade>[];
        final exact = _findGradeByNotificationPayload(grades, payload);
        // If notification carries an explicit entity id not yet in cached data,
        // wait for a fresh network sync instead of opening a stale cached grade.
        if (payload.id.trim().isNotEmpty && exact == null && !fromFreshSync) {
          _deferredNotificationDeepLink = payload;
          if (!_isNetworkDashboardSyncInFlight) {
            unawaited(_loadDashboard(silentIfCached: true));
          }
          return;
        }
        _deferredNotificationDeepLink = null;
        final payloadGrade = _buildFallbackGradeFromPayload(payload);
        final match = exact ??
            payloadGrade ??
            (payload.id.trim().isEmpty && grades.isNotEmpty
                ? grades.first
                : null);
        if (match != null) {
          final target = match;
          final acctKey = TokenStorageService.accountKeyForSession(_session);
          final shouldRevealSurprise = _activePrefs.surpriseGradesEnabled &&
              (payload.extra['isSurprise'] == true ||
                  SurpriseGradeTracker.instance.isGradeConcealed(
                    target,
                    prefs: _activePrefs,
                    accountKey: acctKey,
                  ));
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            AppProvidersScope.maybeOf(context)?.settings.dismissGradeGlow(target);
            if (shouldRevealSurprise) {
              showSurpriseGradeRevealModal(
                context,
                grade: target,
                prefs: _activePrefs,
                accountKey: acctKey,
              );
            } else {
              showGradeInspectionModal(
                context,
                target,
                prefs: _activePrefs,
              );
            }
          });
        }
        break;
      case 'exam':
        _selectBottomTab(0);
        _selectFeedFilter(ActivityFeedFilter.tests);
        final tests = data?.tests ?? const <Test>[];
        final exact = _findTestByNotificationId(tests, payload.id);
        if (payload.id.trim().isNotEmpty && exact == null && !fromFreshSync) {
          _deferredNotificationDeepLink = payload;
          unawaited(_loadDashboard(silentIfCached: true));
          return;
        }
        _deferredNotificationDeepLink = null;
        final match = exact ?? (tests.isNotEmpty ? tests.first : null);
        if (match != null) {
          final target = match;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            showTestInspectionModal(
              context,
              target,
              prefs: _activePrefs,
            );
          });
        }
        break;
      case 'homework':
        if (!_selectDestination(BottomNavDestination.homeworks)) {
          _selectBottomTab(0);
          _selectFeedFilter(ActivityFeedFilter.homeworks);
        }
        final hws = data?.homeworks ?? const <Homework>[];
        final exact = _findHomeworkByNotificationId(hws, payload.id);
        if (payload.id.trim().isNotEmpty && exact == null && !fromFreshSync) {
          _deferredNotificationDeepLink = payload;
          unawaited(_loadDashboard(silentIfCached: true));
          return;
        }
        _deferredNotificationDeepLink = null;
        final match = exact ?? (hws.isNotEmpty ? hws.first : null);
        if (match != null) {
          final target = match;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            showHomeworkInspectionModal(
              context,
              target,
              prefs: _activePrefs,
            );
          });
        }
        break;
      case 'message':
        _deferredNotificationDeepLink = null;
        if (!fromFreshSync) {
          unawaited(_loadDashboard(silentIfCached: true));
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final hasMessagesTab =
              _navDestinations.contains(BottomNavDestination.messages);
          final initialUid = payload.id.isNotEmpty ? payload.id : null;
          if (hasMessagesTab && initialUid == null) {
            _selectDestination(BottomNavDestination.messages);
          } else {
            _openMessagesScreen(initialMessageUid: initialUid);
          }
        });
        break;
      case 'timetable':
      default:
        _selectDestination(BottomNavDestination.timetable);
        if (payload.id.trim().isNotEmpty) {
          final lessons = data?.todaysLessons ?? const <Lesson>[];
          Lesson? exactLesson;
          for (final l in lessons) {
            if (l.uid.trim() == payload.id.trim()) {
              exactLesson = l;
              break;
            }
          }
          if (exactLesson == null && !fromFreshSync) {
            _deferredNotificationDeepLink = payload;
            unawaited(_loadDashboard(silentIfCached: true));
            return;
          }
          _deferredNotificationDeepLink = null;
          if (exactLesson != null) {
            final target = exactLesson;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              showLessonInspectionModal(
                context,
                target,
                prefs: _activePrefs,
              );
            });
          }
        } else {
          _deferredNotificationDeepLink = null;
        }
        break;
    }
  }

  void _syncHomeWidgetsFromDashboard(
    DashboardData data, {
    bool forceUpcomingRefresh = false,
  }) {
    if (!isAndroidPlatform || !mounted) return;
    final themeAccent = Theme.of(context).colorScheme.primary;
    final completedIds = AppProvidersScope.maybeOf(context)
            ?.settings
            .completedHomeworkIds ??
        _fallbackCompletedHomeworkIds;
    unawaited(
      HomeWidgetSyncService.instance
          .syncFromDashboard(
            dashboard: data,
            kretaClient: widget.kretaClient,
            prefs: _activePrefs,
            themeAccent: themeAccent,
            nowOverride: widget.clock?.call(),
            forceUpcomingRefresh: forceUpcomingRefresh,
          )
          .catchError((_) {}),
    );
    unawaited(
      HomeWidgetSyncService.instance
          .syncHomeworks(
            homeworks: data.homeworks,
            completedHomeworkIds: completedIds,
            prefs: _activePrefs,
            themeAccent: themeAccent,
            nowOverride: widget.clock?.call(),
          )
          .catchError((_) => false),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      TintaLiquidGlassManager.forceGlassRebindAndResume();
      _homeRoutePaused.value = !(_subscribedRoute?.isCurrent ?? true);
      if (!_homeRoutePaused.value) {
        _homeRouteResumeEpoch.value++;
      }
      if (_countdownTimer == null || !(_countdownTimer?.isActive ?? false)) {
        _startCountdownTimer();
      }
      _maybeSyncCommuteOnTick(forceWindowCheck: true);
      unawaited(_checkPendingOpenTimetableTab());
      unawaited(_checkPendingNotificationDeepLink());
      if (isAndroidPlatform || isIOSPlatform) {
        final currentData = _data;
        if (currentData != null) {
          _syncHomeWidgetsFromDashboard(currentData);
        } else if (_activePrefs.liveActivityEnabled) {
          unawaited(
            HomeWidgetSyncService.instance
                .refreshLiveUpdateNow()
                .catchError((_) => false),
          );
        }
      }
      // Automatic debounced silent refresh when resuming from background in RAM.
      final now = _now();
      final canSilentRefresh = !_activePrefs.demoModeEnabled &&
          TokenStorageService.reauthRequiredNotifier.value == null &&
          !_isLoading &&
          !_isRefreshing &&
          !_isNetworkDashboardSyncInFlight &&
          (_lastDashboardNetworkSyncAt == null ||
              now.difference(_lastDashboardNetworkSyncAt!) >=
                  _resumeSilentRefreshDebounce);
      if (canSilentRefresh) {
        unawaited(_loadDashboard(silentIfCached: true));
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _pauseBackgroundWorkForExit();
    }
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    final navCanPop = Navigator.maybeOf(context)?.canPop() ?? false;
    if (_selectedIndex == 0 && !navCanPop) {
      _countdownTimer?.cancel();
      _countdownTimer = null;
      TintaLiquidGlassManager.setPredictiveBackActive(true);
    }
    return super.handleStartBackGesture(backEvent);
  }

  @override
  void handleCancelBackGesture() {
    final navCanPop = Navigator.maybeOf(context)?.canPop() ?? false;
    if (_selectedIndex == 0 && !navCanPop) {
      TintaLiquidGlassManager.setPredictiveBackActive(false);
      if (mounted &&
          (_countdownTimer == null || !(_countdownTimer?.isActive ?? false))) {
        _startCountdownTimer();
      }
    }
    super.handleCancelBackGesture();
  }

  @override
  void handleCommitBackGesture() {
    final navCanPop = Navigator.maybeOf(context)?.canPop() ?? false;
    if (_selectedIndex == 0 && !navCanPop) {
      _pauseBackgroundWorkForExit();
    }
    super.handleCommitBackGesture();
  }

  void _maybeSyncCommuteOnTick({bool forceWindowCheck = false}) {
    final data = _data;
    if (data == null) return;
    final lessons = data.todaysLessons;
    final prefs = _activePrefs;
    final scope = context.getInheritedWidgetOfExactType<AppProvidersScope>();
    final now = _now();

    if (!prefs.transitCardEnabled || !prefs.transitConfigured) {
      if (scope != null) {
        scope.commute.revalidateForNow(now, todaysLessons: lessons);
      } else if (_commuteEval != null || _commuteLoading) {
        setState(() {
          _commuteEval = null;
          _commuteLoading = false;
        });
      }
      return;
    }

    final currentWindow = MenetrendService.commuteWindowForLessons(
      now: now,
      lessons: lessons,
    );
    if (scope != null) {
      scope.commute.revalidateForNow(now, todaysLessons: lessons);
    } else if (_commuteEval != null) {
      final nextEval = MenetrendService.filterVisibleEvaluation(
        evaluation: _commuteEval,
        todaysLessons: lessons,
        prefs: prefs,
        now: now,
      );
      final changed = nextEval == null ||
          !_commuteEval!.isMeaningfullyEqual(nextEval) ||
          _commuteEval!.minutesUntilDeparture != nextEval.minutesUntilDeparture ||
          _commuteEval!.minutesUntilWalkStart != nextEval.minutesUntilWalkStart;
      if (changed) {
        setState(() => _commuteEval = nextEval);
      }
    }

    final minuteBucket = now.millisecondsSinceEpoch ~/ 60000;
    if (minuteBucket != _lastCommuteMinuteBucket ||
        currentWindow != _lastTickedCommuteWindow) {
      _lastCommuteMinuteBucket = minuteBucket;
      _lastTickedCommuteWindow = currentWindow;
      _commuteTick.value++;
    }

    final windowChanged =
        !_hasInitialCommuteSynced || currentWindow != _lastCommuteWindow;
    final stalePeriod = now.difference(_lastCommuteSyncAt).abs() >=
        const Duration(seconds: 60);
    if (windowChanged ||
        (forceWindowCheck && stalePeriod) ||
        (currentWindow != null && stalePeriod)) {
      _lastCommuteWindow = currentWindow;
      _lastCommuteSyncAt = now;
      _hasInitialCommuteSynced = true;
      unawaited(_refreshCommute(allowDelayNotifications: windowChanged));
    }
  }

  Widget _maybeHomeEntrance(Widget child, int index, {Key? key}) =>
      child.staggeredEntrance(
        index,
        animationKey: key,
        enabled: _homeEntranceActive,
      );

  UserProfilePrefs get _activePrefs {
    final scope = context.getInheritedWidgetOfExactType<AppProvidersScope>();
    return (scope?.settings.prefs ?? widget.prefs).effectiveForPlatform();
  }

  Future<void> _hydrateFallbackCompletedHomeworkIds() async {
    final ids = await SettingsProvider.loadCompletedHomeworkIdsFromPrefs();
    if (!mounted || ids.isEmpty) return;
    if (context.getInheritedWidgetOfExactType<AppProvidersScope>() != null) {
      return;
    }
    setState(() => _fallbackCompletedHomeworkIds = ids);
  }

  String get _dismissedUnexcusedPrefsKey =>
      'dismissed_unexcused_omission_ids_${TokenStorageService.accountKeyForSession(_session)}';

  Future<void> _loadDismissedUnexcusedOmissionIds() async {
    final sp = await SharedPreferences.getInstance();
    final saved = sp.getStringList(_dismissedUnexcusedPrefsKey) ?? const <String>[];
    if (!mounted) return;
    setState(() {
      _dismissedUnexcusedOmissionIds = saved.toSet();
      _dismissedUnexcusedLoaded = true;
    });
  }

  Future<void> _dismissUnexcusedBanner(List<Omission> currentUnexcused) async {
    final updated = <String>{
      ..._dismissedUnexcusedOmissionIds,
      ...currentUnexcused.map(OmissionsSummary.omissionIdentityKey),
    };
    setState(() {
      _dismissedUnexcusedOmissionIds = updated;
      _dismissedUnexcusedLoaded = true;
    });
    final sp = await SharedPreferences.getInstance();
    await sp.setStringList(_dismissedUnexcusedPrefsKey, updated.toList());
  }

  bool _isHomeworkCompleted(Homework homework) {
    final scope = context.getInheritedWidgetOfExactType<AppProvidersScope>();
    if (scope != null) {
      return scope.settings.isHomeworkCompleted(homework);
    }
    return _fallbackCompletedHomeworkIds
        .contains(SettingsProvider.homeworkCompletionKey(homework));
  }

  void _setHomeworkCompletionState(Homework homework, bool completed) {
    final scope = context.getInheritedWidgetOfExactType<AppProvidersScope>();
    if (scope != null) {
      unawaited(scope.settings.setHomeworkCompleted(homework, completed));
      return;
    }
    final key = SettingsProvider.homeworkCompletionKey(homework);
    final next = Set<String>.from(_fallbackCompletedHomeworkIds);
    final changed = completed ? next.add(key) : next.remove(key);
    if (!changed) return;
    setState(() => _fallbackCompletedHomeworkIds = next);
    unawaited(SettingsProvider.saveCompletedHomeworkIdsToPrefs(next));
  }

  void _toggleHomeworkCompletion(Homework homework, String subjectTitle) {
    HapticFeedback.selectionClick();
    final nextCompleted = !_isHomeworkCompleted(homework);
    _setHomeworkCompletionState(homework, nextCompleted);
    if (!mounted) return;
    TintaToast.dismissCurrent();
    if (nextCompleted) {
      TintaToast.success(
        context,
        uwu('Kész: $subjectTitle házi feladat'),
        duration: const Duration(seconds: 4),
        actionLabel: uwu('Visszavonás'),
        onAction: () {
          if (!mounted) return;
          _setHomeworkCompletionState(homework, false);
        },
      );
    }
  }

  Future<void> _markAllPendingHomeworksCompleted(
    List<Homework> pendingHomeworks,
  ) async {
    if (pendingHomeworks.isEmpty) return;
    HapticFeedback.mediumImpact();
    final scope = context.getInheritedWidgetOfExactType<AppProvidersScope>();
    if (scope != null) {
      await scope.settings.markAllHomeworksCompleted(pendingHomeworks);
    } else {
      final next = Set<String>.from(_fallbackCompletedHomeworkIds);
      var changed = false;
      for (final hw in pendingHomeworks) {
        final key = SettingsProvider.homeworkCompletionKey(hw).trim();
        if (key.isNotEmpty && next.add(key)) {
          changed = true;
        }
      }
      if (changed) {
        if (mounted) {
          setState(() => _fallbackCompletedHomeworkIds = next);
        }
        await SettingsProvider.saveCompletedHomeworkIdsToPrefs(next);
      }
    }
    if (!mounted) return;
    TintaToast.dismissCurrent();
    TintaToast.success(
      context,
      uwu('Összes házi feladat késznek jelölve (${pendingHomeworks.length})'),
    );
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.prefs.demoModeEnabled != _lastDemoModeActive) {
      _applyDemoModeTransition(widget.prefs.demoModeEnabled);
    }
    final scope = context.getInheritedWidgetOfExactType<AppProvidersScope>();
    if (scope != null) {
      // CommuteProvider listens to SettingsProvider directly and handles both
      // instant local recalculation (e.g. walking speed) and non-spammy sync.
      return;
    }

    final oldP = oldWidget.prefs;
    final newP = widget.prefs;
    if (oldP == newP) return;

    final transitEnabledOrConfiguredChanged =
        oldP.transitCardEnabled != newP.transitCardEnabled ||
            oldP.transitHomeStation != newP.transitHomeStation ||
            oldP.transitSchoolStation != newP.transitSchoolStation ||
            oldP.transitAllowTrain != newP.transitAllowTrain ||
            oldP.transitAllowCoach != newP.transitAllowCoach ||
            oldP.transitAllowLocalBus != newP.transitAllowLocalBus ||
            oldP.transitAllowTramSubway != newP.transitAllowTramSubway ||
            oldP.homeAddress != newP.homeAddress ||
            oldP.schoolAddress != newP.schoolAddress ||
            oldP.extras != newP.extras;

    final localCommuteOnlyChanged =
        oldP.walkingSpeedKmh != newP.walkingSpeedKmh ||
            oldP.walkingDurationMinutes != newP.walkingDurationMinutes ||
            oldP.walkHomeToBusMinutes != newP.walkHomeToBusMinutes ||
            oldP.walkHomeToTrainMinutes != newP.walkHomeToTrainMinutes ||
            oldP.walkSchoolToBusMinutes != newP.walkSchoolToBusMinutes ||
            oldP.walkSchoolToTrainMinutes != newP.walkSchoolToTrainMinutes ||
            oldP.transitAlertBufferMinutes != newP.transitAlertBufferMinutes ||
            oldP.transitNotificationsEnabled !=
                newP.transitNotificationsEnabled ||
            oldP.favoriteRoute1stPeriod != newP.favoriteRoute1stPeriod ||
            oldP.favoriteRoute2ndPeriod != newP.favoriteRoute2ndPeriod;

    if (!newP.transitCardEnabled || !newP.transitConfigured) {
      if (_commuteEval != null || _commuteLoading) {
        setState(() {
          _commuteEval = null;
          _commuteLoading = false;
        });
      }
      MenetrendService.cancelAlarms();
      return;
    }

    if ((localCommuteOnlyChanged || transitEnabledOrConfiguredChanged) &&
        _commuteEval != null) {
      final recalculated = _commuteEval!.recalculateForPrefs(newP);
      final filtered = MenetrendService.filterVisibleEvaluation(
        evaluation: recalculated,
        todaysLessons: _data?.todaysLessons,
        prefs: newP,
        now: _now(),
      );
      setState(() => _commuteEval = filtered);
      if (filtered != null) {
        MenetrendService.syncNotificationsForEvaluation(
          evaluation: filtered,
          prefs: newP,
          allowDelayNotification: false,
        );
      } else {
        MenetrendService.cancelAlarms();
      }
    }

    if (transitEnabledOrConfiguredChanged ||
        (localCommuteOnlyChanged && _commuteEval == null && _data != null)) {
      _refreshCommute(allowDelayNotifications: false);
    }
  }

  @override
  void dispose() {
    if (_subscribedRoute != null) {
      appRouteObserver.unsubscribe(this);
      _subscribedRoute = null;
    }
    _cancelDockLongPress();
    _setMainTabSwipeActive(false);
    _setBackdropScrollMotionActive(false);
    WidgetsBinding.instance.removeObserver(this);
    TokenStorageService.sessionNotifier.removeListener(_onGlobalSessionChanged);
    DemoDataService.instance.revision.removeListener(_onDemoRevisionChanged);
    if (isAndroidPlatform || isIOSPlatform) {
      HomeWidgetSyncService.instance.openTimetableSignal
          .removeListener(_onOpenTimetableSignal);
      HomeWidgetSyncService.instance.openHomeworkSignal
          .removeListener(_onOpenHomeworkSignal);
    }
    KretaNotificationService.instance.deepLinkNotifier
        .removeListener(_onNotificationDeepLinkChanged);
    KretaNotificationService.instance.backgroundFetchRequested
        .removeListener(_onBackgroundFetchRequested);
    _settingsProvider?.removeListener(_onSettingsChangedForDemo);
    _countdownTimer?.cancel();
    _countdownTick.dispose();
    _commuteTick.dispose();
    _homeRoutePaused.dispose();
    _homeRouteResumeEpoch.dispose();
    _topScrimOpacityNotifier.dispose();
    _homeScrollOffsetNotifier.dispose();
    _selectedIndexNotifier.dispose();
    _tabPageController.dispose();
    super.dispose();
  }

  CommuteEvaluation? _commuteEval;
  bool _commuteLoading = false;
  final MenetrendService _menetrendService = MenetrendService();

  Future<void> _refreshCommute({bool allowDelayNotifications = true}) async {
    final epoch = ++_commuteSyncEpoch;
    try {
      final scope = context.getInheritedWidgetOfExactType<AppProvidersScope>();
      final lessons = _data?.todaysLessons ?? const <Lesson>[];
      final now = _now();
      final window = MenetrendService.commuteWindowForLessons(
        now: now,
        lessons: lessons,
      );
      _lastCommuteWindow = window;
      _lastCommuteSyncAt = now;
      _hasInitialCommuteSynced = true;

      if (scope != null) {
        await scope.commute.syncLive(
          todaysLessons: lessons,
          allowDelayNotifications: allowDelayNotifications,
          nowOverride: widget.clock?.call(),
        );
        return;
      }

      final prefs = _activePrefs;
      if (!prefs.transitCardEnabled || !prefs.transitConfigured || window == null) {
        if (_commuteEval != null || _commuteLoading) {
          setState(() {
            _commuteEval = null;
            _commuteLoading = false;
          });
        }
        unawaited(MenetrendService.cancelAlarms().catchError((_) {}));
        return;
      }
      if (_commuteEval != null && _commuteEval!.isMorningMode != window) {
        setState(() => _commuteEval = null);
      }
      if (_commuteEval == null && !_commuteLoading) {
        setState(() => _commuteLoading = true);
      }
      final eval = await _menetrendService.fetchLiveCommuteEvaluation(
        todaysLessons: lessons,
        prefs: prefs,
        nowOverride: widget.clock?.call(),
      );
      if (!mounted || epoch != _commuteSyncEpoch) return;
      setState(() {
        _commuteEval = eval;
        _commuteLoading = false;
      });
      if (eval != null) {
        unawaited(
          MenetrendService.syncNotificationsForEvaluation(
            evaluation: eval,
            prefs: prefs,
            allowDelayNotification: allowDelayNotifications,
          ).then<void>((_) {}, onError: (_, _) {}),
        );
      }
    } catch (_) {
      if (mounted && epoch == _commuteSyncEpoch && _commuteLoading) {
        setState(() => _commuteLoading = false);
      }
    }
  }

  Future<void> _handleInPlaceReauthenticate() async {
    if (_isReauthenticating || !mounted) return;
    setState(() => _isReauthenticating = true);
    try {
      StoredSession? freshSession;
      if (widget.onReauthenticate != null) {
        freshSession = await widget.onReauthenticate!();
      } else {
        freshSession = await Navigator.of(context).push<StoredSession>(
          MaterialPageRoute(
            builder: (_) => WebViewLoginScreen(
              kretaClient: widget.kretaClient,
              initialInstituteCode: _session.instituteCode,
              initialUsername: _session.userName,
            ),
          ),
        );
      }
      if (!mounted) return;
      if (freshSession != null) {
        TokenStorageService.clearReauthRequired();
        setState(() {
          _session = freshSession!;
          _realSessionBackup = freshSession;
          _error = null;
        });
        TintaToast.success(context, 'Újrahitelesítés sikeres!');
        unawaited(_loadDashboard(silentIfCached: true));
      }
    } catch (e) {
      if (mounted) {
        TintaToast.error(context, TintaErrorState.friendlyTitleFor(e));
      }
    } finally {
      if (mounted) {
        setState(() => _isReauthenticating = false);
      }
    }
  }

  Future<void> _handleHomePullToRefresh() async {
    if (_isRefreshing) return;
    if (mounted) {
      setState(() {
        _isRefreshing = true;
        if (_activePrefs.greetingSubtitleMode ==
            GreetingSubtitleMode.funFacts) {
          if (GreetingUtils.hasFunFactsLoaded) {
            GreetingUtils.pickFunFact(forceRefresh: true);
            _funFactEpoch++;
          } else {
            _ensureFunFactsLoadedIfNeeded();
          }
        }
      });
    }
    try {
      context
          .getInheritedWidgetOfExactType<AppProvidersScope>()
          ?.settings
          .clearAllGradeGlows();
      await _loadDashboard().timeout(const Duration(seconds: 15));
    } catch (e) {
      if (mounted && _data != null) {
        TintaToast.error(context, TintaErrorState.friendlyTitleFor(e));
      }
    } finally {
      if (mounted) {
        setState(() {
          _isRefreshing = false;
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _loadDashboard({bool silentIfCached = false}) async {
    final loadEpoch = ++_dashboardLoadEpoch;
    if (_activePrefs.demoModeEnabled) {
      final demoData = DemoDataService.instance.buildDashboardData(
        nowOverride: widget.clock?.call(),
      );
      if (!mounted || loadEpoch != _dashboardLoadEpoch) return;
      setState(() {
        _session = demoData.activeSession;
        _data = demoData;
        _messagesOverride = null;
        _isLoading = false;
        _error = null;
      });
      return;
    }

    try {
      if (_data == null) {
        DashboardData? cached;
        try {
          cached = await widget.kretaClient
              .loadCachedDashboard(_session)
              .timeout(const Duration(seconds: 4));
        } catch (_) {
          cached = null;
        }
        if (!mounted ||
            loadEpoch != _dashboardLoadEpoch ||
            _activePrefs.demoModeEnabled) {
          return;
        }
        if (cached != null && _data == null) {
          final playInitialEntrance = !_homeInitialEntrancePlayed;
          setState(() {
            _data = cached;
            _isLoading = false;
            _error = null;
            if (playInitialEntrance) {
              _homeInitialEntrancePlayed = true;
              _homeEntranceActive = true;
            }
          });
          final settings = context
              .getInheritedWidgetOfExactType<AppProvidersScope>()
              ?.settings;
          if (settings != null) {
            unawaited(settings.ingestGrades(cached.allGrades).catchError((_) {}));
          }
          if (_activePrefs.surpriseGradesEnabled) {
            final acctKey = TokenStorageService.accountKeyForSession(_session);
            if (cached.allGrades.isNotEmpty) {
              unawaited(
                SurpriseGradeTracker.instance.seedBaselineIfNeeded(
                  acctKey,
                  cached.allGrades,
                ),
              );
            } else {
              unawaited(SurpriseGradeTracker.instance.ensureLoaded(acctKey));
            }
          }
          if (playInitialEntrance) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _homeEntranceActive = false;
            });
          }
          unawaited(_refreshCommute(allowDelayNotifications: false));
          _syncHomeWidgetsFromDashboard(cached);
          final deferred = _deferredNotificationDeepLink;
          if (deferred != null) {
            _handleNotificationDeepLink(deferred, fromFreshSync: false);
          }
        }
      }

      if (mounted && _data == null && loadEpoch == _dashboardLoadEpoch) {
        setState(() {
          _isLoading = true;
          _error = null;
        });
      }

      final previousRefreshToken = _session.refreshToken;
      final hadExistingData = _data != null;
      _isNetworkDashboardSyncInFlight = true;
      final result = await widget.kretaClient
          .fetchDashboardData(_session)
          .timeout(const Duration(seconds: 15));
      _isNetworkDashboardSyncInFlight = false;
      _lastDashboardNetworkSyncAt = _now();
      if (!mounted ||
          loadEpoch != _dashboardLoadEpoch ||
          _activePrefs.demoModeEnabled) {
        return;
      }
      TokenStorageService.clearReauthRequired();
      final playInitialEntrance =
          !_homeInitialEntrancePlayed && !silentIfCached && !hadExistingData;
      setState(() {
        _session = result.activeSession;
        _realSessionBackup = result.activeSession;
        _data = result;
        _realDataBackup = result;
        _messagesOverride = null;
        _isLoading = false;
        _error = null;
        if (playInitialEntrance) {
          _homeInitialEntrancePlayed = true;
          _homeEntranceActive = true;
        }
      });
      final settings = context
          .getInheritedWidgetOfExactType<AppProvidersScope>()
          ?.settings;
      if (settings != null) {
        unawaited(settings.ingestGrades(result.allGrades).catchError((_) {}));
      }
      if (_activePrefs.surpriseGradesEnabled && result.allGrades.isNotEmpty) {
        unawaited(
          SurpriseGradeTracker.instance.seedBaselineIfNeeded(
            TokenStorageService.accountKeyForSession(result.activeSession),
            result.allGrades,
          ),
        );
      }
      if (settings != null) {
        if (!_activePrefs.demoModeEnabled &&
            !DemoDataService.isDemoSession(result.activeSession)) {
          final fetchedKey =
              TokenStorageService.accountKeyForSession(result.activeSession);
          unawaited(() async {
            const storage = TokenStorageService();
            await storage.upsertSavedAccount(
              result.activeSession,
              studentName: result.student?.name,
              instituteName: result.student?.instituteName,
              setAsActive: false,
            );
            if (fetchedKey != settings.activeAccountKey) return;
            final updated = await storage.loadSavedAccounts();
            if (fetchedKey != settings.activeAccountKey) return;
            settings.updateSavedAccounts(updated);
          }().catchError((_) {}));
        }
      }
      if (playInitialEntrance) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _homeEntranceActive = false;
        });
      }
      unawaited(_refreshCommute());
      if (isAndroidPlatform) {
        unawaited(
          WearSyncService.instance
              .cacheSessionSnapshot(
                session: result.activeSession,
                student: result.student,
                nickname: _activePrefs.nickname,
                recentGrades: result.allGrades,
                upcomingExams: result.tests,
              )
              .catchError((_) => false),
        );
        if (result.activeSession.refreshToken != previousRefreshToken) {
          unawaited(
            WearSyncService.instance
                .syncSessionToWatch(
                  session: result.activeSession,
                  student: result.student,
                  nickname: _activePrefs.nickname,
                  forceSync: false,
                  recentGrades: result.allGrades,
                  upcomingExams: result.tests,
                )
                .catchError((_) => false),
          );
        }
        final dashboardDigest =
            '${WearSyncService.serializeRecentGradesJson(result.allGrades)}|${WearSyncService.serializeUpcomingExamsJson(result.tests)}';
        if ((result.student != null && !_hasPushedWearProfileMetadata) ||
            dashboardDigest != _lastWearDashboardDigest) {
          _hasPushedWearProfileMetadata = true;
          _lastWearDashboardDigest = dashboardDigest;
          unawaited(_syncWearStudentMetadataIfConnected(result));
        }
        unawaited(
          CalendarSyncService.instance
              .syncFromDashboardIfEnabled(
                result,
                prefs: _activePrefs,
                fetchLessonsForRange: (from, to) => widget.kretaClient
                    .fetchTimetableForRange(result.activeSession, from: from, to: to),
              )
              .then<void>((_) {}, onError: (_, _) {}),
        );
      }
      unawaited(
        _processUpcomingNotifications(result).then<void>((_) {}, onError: (_, _) {}),
      );
      _syncHomeWidgetsFromDashboard(result);
      final deferred = _deferredNotificationDeepLink;
      if (deferred != null) {
        _handleNotificationDeepLink(deferred, fromFreshSync: true);
      }
    } on VerifiedInvalidGrantException catch (e) {
      // ZERO AUTO-KICK POLICY:
      // Never wipe local cached data or instantly kick the user to LoginScreen!
      // Keep cached timetable/grades visible and surface the non-destructive
      // "A munkamenet lejárt - Újrahitelesítés szükséges" banner with in-place
      // KRÉTA WebAuth recovery.
      TokenStorageService.markReauthRequired(
        'A munkamenet lejárt (HTTP ${e.httpStatusCode}).',
      );
      unawaited(
        TokenStorageService.recordAuthEvent(
          caller: 'HomeScreen._loadDashboard',
          action: 'reauth_banner_shown_zero_kick',
          httpStatus: e.httpStatusCode,
          errorSnippet: e.responseBody,
        ).catchError((_) {}),
      );
      if (!mounted || loadEpoch != _dashboardLoadEpoch) return;
      setState(() {
        _isLoading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted || loadEpoch != _dashboardLoadEpoch) return;
      final hasCached = _data != null;
      setState(() {
        _isLoading = false;
        if (!hasCached) {
          _error = e.toString();
        } else {
          _error = null;
        }
      });
      if (hasCached && !silentIfCached) {
        TintaToast.error(context, TintaErrorState.friendlyTitleFor(e));
      }
      final deferredOnErr = _deferredNotificationDeepLink;
      if (deferredOnErr != null && _data != null) {
        _handleNotificationDeepLink(deferredOnErr, fromFreshSync: true);
      }
    } finally {
      if (loadEpoch == _dashboardLoadEpoch) {
        _isNetworkDashboardSyncInFlight = false;
      }
      if (mounted && loadEpoch == _dashboardLoadEpoch && _isLoading) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _syncWearStudentMetadataIfConnected(DashboardData data) async {
    if (!isAndroidPlatform) return;
    try {
      final status = await WearSyncService.instance.getConnectionStatus();
      if (!status.isConnected || !mounted) return;
      final nickname = _activePrefs.nickname;
      await WearSyncService.instance.syncSessionToWatch(
        session: data.activeSession,
        student: data.student,
        nickname: nickname,
        forceSync: false,
        recentGrades: data.allGrades,
        upcomingExams: data.tests,
      );
      if (!mounted) return;
      await WearSyncService.instance.syncDashboardToWatch(
        session: data.activeSession,
        student: data.student,
        nickname: nickname,
        recentGrades: data.allGrades,
        upcomingExams: data.tests,
      );
    } catch (_) {}
  }

  List<BottomNavDestination> get _navDestinations =>
      _activePrefs.bottomNavDestinations;

  int get _homeTabIndex =>
      _navDestinations.indexOf(BottomNavDestination.home);

  int get _timetableTabIndex =>
      _navDestinations.indexOf(BottomNavDestination.timetable);

  List<KretaMessage>? _messagesOverride;

  /// Proactively scans remaining lessons today plus the next 6 days so
  /// upcoming substitution and cancellation notifications trigger immediately
  /// BEFORE the lesson starts rather than after it ends.
  Future<void> _processUpcomingNotifications(DashboardData result) async {
    final now = _now();
    List<Lesson> upcomingLessons = const <Lesson>[];
    if (!DemoDataService.isDemoSession(result.activeSession)) {
      final today = DateUtils.dateOnly(now);
      final horizonEnd = today.add(const Duration(days: 6));
      try {
        upcomingLessons = await widget.kretaClient
            .fetchTimetableForRange(
              result.activeSession,
              from: today,
              to: horizonEnd,
            )
            .timeout(const Duration(seconds: 10));
      } catch (_) {
        upcomingLessons = const <Lesson>[];
      }
    }
    if (!mounted) return;
    await KretaNotificationService.instance.processDashboardDiff(
      dashboard: result,
      extraLessons: upcomingLessons,
      profilePrefs: _activePrefs,
      nowOverride: now,
    );
    if (!mounted) return;
    final settings = AppProvidersScope.maybeOf(context)?.settings;
    final completedIds = settings?.completedHomeworkIds ??
        _fallbackCompletedHomeworkIds;
    final combinedLessons = <Lesson>[
      ...result.todaysLessons,
      ...upcomingLessons,
    ];
    unawaited(
      HomeworkReminderService.instance
          .syncReminders(
            homeworks: result.homeworks,
            lessons: combinedLessons,
            completedHomeworkIds: completedIds,
            prefs: _activePrefs,
            accountKey: TokenStorageService.accountKeyForSession(
              result.activeSession,
            ),
            nowOverride: now,
          )
          .catchError((_) {}),
    );
  }

  int get _unreadMessagesCount {
    final list = _messagesOverride ?? _data?.messages ?? const <KretaMessage>[];
    return list.where((m) => !m.isRead && !m.isSent).length;
  }

  void _selectBottomTab(int idx) {
    final navTabs = _navDestinations;
    if (idx < 0 || idx >= navTabs.length) return;
    final nextDest = navTabs[idx];
    if (_selectedIndex == idx && _activeDestination == nextDest) return;
    HapticFeedback.lightImpact();
    setState(() {
      if (_timetableTabIndex >= 0 &&
          _selectedIndex == _timetableTabIndex &&
          idx != _timetableTabIndex) {
        _isImmersiveWeeklyMode = false;
      }
      _selectedIndex = idx;
      _selectedIndexNotifier.value = idx;
      _activeDestination = nextDest;
    });
    _syncTopScrimOpacityForTab(idx);
    widget.onTabChanged?.call(idx);
    if (_tabPageController.hasClients) {
      final epoch = ++_mainTabAnimEpoch;
      _isProgrammaticTabSwitch = true;
      _programmaticTargetTabIndex = idx;
      _tabPageController
          .animateToPage(
            idx,
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
          )
          .whenComplete(() {
        if (!mounted || epoch != _mainTabAnimEpoch) return;
        _isProgrammaticTabSwitch = false;
        _programmaticTargetTabIndex = null;
      });
    }
  }

  bool _selectDestination(BottomNavDestination dest) {
    final idx = _navDestinations.indexOf(dest);
    if (idx < 0) return false;
    _selectBottomTab(idx);
    return true;
  }

  void _openBottomNavCustomizer() {
    _cancelDockLongPress();
    showBottomNavCustomizerSheet(
      context: context,
      prefs: _activePrefs,
      onPrefsChanged: widget.onPrefsChanged,
    );
  }

  void _openMessagesScreen({String? initialMessageUid}) {
    HapticFeedback.lightImpact();
    final currentMessages =
        _messagesOverride ?? _data?.messages ?? const <KretaMessage>[];
    final currentPrefs = _activePrefs;
    Navigator.of(context).push(
      SmoothSharedAxisRoute(
        page: Scaffold(
          appBar: AppBar(
            title: Text(uwu('Üzenetek')),
          ),
          body: ChristmasAndBackgroundOverlay(
            prefs: currentPrefs,
            child: MoreScreen(
              session: _session,
              student: _data?.student,
              kretaClient: widget.kretaClient,
              dashboardData: _data,
              initialOmissions: _data?.omissions ?? const <Omission>[],
              initialMessages: currentMessages,
              prefs: currentPrefs,
              onPrefsChanged: widget.onPrefsChanged,
              onLogout: widget.onLogout,
              messagesOnly: true,
              initialMessageUid: initialMessageUid,
              onMessagesChanged: (updated) {
                if (mounted) {
                  setState(() => _messagesOverride = updated);
                }
              },
            ),
          ),
        ),
      ),
    );
  }

  String get _activeTabHeroPrefix => switch (_activeDestination) {
        BottomNavDestination.home => 'home',
        BottomNavDestination.grades => 'grades',
        BottomNavDestination.timetable => 'timetable',
        BottomNavDestination.absences => 'absences',
        _ => _activeDestination.id,
      };

  Widget _buildTopBarStreakBadge(
    ThemeData theme,
    ColorScheme scheme,
    String accountKey,
  ) {
    final min = MinimalistTokens.of(_activePrefs);
    return Padding(
      padding: EdgeInsets.only(right: min.enabled ? 6 : 8),
      child: Center(
        child: GradeStreakHeaderPill(
          allGrades: _data?.allGrades ?? const <Grade>[],
          omissions: _data?.omissions ?? const <Omission>[],
          accountKey: accountKey,
          prefs: _activePrefs,
          compact: true,
          headerMode: true,
          heroTag: '${_activeTabHeroPrefix}_grade_streak_badge_hero',
        ),
      ),
    );
  }

  void _openProfileAndSettingsModal([BuildContext? anchorContext]) {
    final currentPrefs = _activePrefs;
    showStreamlinedProfileSheet(
      context: context,
      student: _data?.student,
      session: _session,
      kretaClient: widget.kretaClient,
      dashboardData: _data,
      prefs: currentPrefs,
      heroTag: '${_activeTabHeroPrefix}_profile_avatar_hero',
      sourceRect: captureSourceRect(anchorContext),
      onPrefsChanged: widget.onPrefsChanged,
      unreadMessagesCount: _unreadMessagesCount,
      onOpenMessages: _openMessagesScreen,
      onOpenWrapped: _openTintaWrapped,
      onOpenFullSettings: () {
        Navigator.of(context).push(
          SmoothSharedAxisRoute(
            page: AppSettingsScreen(
              session: _session,
              student: _data?.student,
              kretaClient: widget.kretaClient,
              dashboardData: _data,
              prefs: _activePrefs,
              onPrefsChanged: widget.onPrefsChanged,
              onLogout: widget.onLogout,
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppProvidersScope.maybeOf(context);
    if (scope == null) {
      return _buildHomeScaffold(context, widget.prefs);
    }
    return ProviderSelector<SettingsProvider, (UserProfilePrefs, int)>(
      listenable: scope.settings,
      selector: (s) => (s.prefs, s.completedHomeworkVersion),
      builder: (context, selected, _) =>
          _buildHomeScaffold(context, selected.$1),
    );
  }

  void _syncNavDestinations(List<BottomNavDestination> navTabs) {
    if (_lastSyncedNavDestinations.length == navTabs.length) {
      var same = true;
      for (int i = 0; i < navTabs.length; i++) {
        if (_lastSyncedNavDestinations[i] != navTabs[i]) {
          same = false;
          break;
        }
      }
      if (same) return;
    }
    _lastSyncedNavDestinations = List<BottomNavDestination>.from(navTabs);
    int nextIdx = navTabs.indexOf(_activeDestination);
    if (nextIdx < 0) {
      nextIdx = _selectedIndex.clamp(0, navTabs.length - 1);
    }
    _selectedIndex = nextIdx;
    _selectedIndexNotifier.value = nextIdx;
    _activeDestination = navTabs[nextIdx];
    if (_timetableTabIndex != _selectedIndex && _isImmersiveWeeklyMode) {
      _isImmersiveWeeklyMode = false;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_tabPageController.hasClients) return;
      final currentPage = _tabPageController.page?.round();
      if (currentPage != _selectedIndex) {
        _tabPageController.jumpToPage(_selectedIndex);
      }
    });
  }

  ({
    String greetingText,
    String? subtitleText,
    GreetingSubtitleMode subtitleMode,
    bool isFunFactMode,
    String activeAcctKey,
  }) _resolveHomeHeaderInfo(UserProfilePrefs activePrefs) {
    final student = _data?.student;
    final activeAcctKey = TokenStorageService.accountKeyForSession(_session);
    final resolvedName = GreetingUtils.resolveDisplayName(
      customNickname: activePrefs.demoModeEnabled
          ? null
          : activePrefs.nicknameForAccount(activeAcctKey),
      fullStudentName: student?.name,
    );
    final greetingText = GreetingUtils.buildGreeting(
      name: resolvedName,
      now: _now(),
      uwuMode: activePrefs.uwuModeEnabled,
      funGreetingsEnabled: activePrefs.funGreetingsEnabled,
    );
    final isMin = activePrefs.minimalistModeEnabled;
    final subtitleMode = activePrefs.greetingSubtitleMode;
    final isFunFactMode = subtitleMode == GreetingSubtitleMode.funFacts;
    if (!isMin && isFunFactMode && !GreetingUtils.hasFunFactsLoaded) {
      _ensureFunFactsLoadedIfNeeded();
    }
    final now = _now();
    final subtitleText = isMin
        ? null
        : GreetingUtils.buildGreetingSubtitle(
            mode: subtitleMode,
            now: now,
            todaysLessons: _data?.todaysLessons ?? const <Lesson>[],
            tests: _data?.tests ?? const <Test>[],
            hasLoadedData: _data != null,
            schoolName: student?.instituteName ?? _session.instituteCode,
            uwuMode: activePrefs.uwuModeEnabled,
          );
    if (subtitleMode == GreetingSubtitleMode.finishTime && _data != null) {
      _lastFinishTimeLabel = GreetingUtils.buildFinishTimeSubtitle(
        _data?.todaysLessons ?? const <Lesson>[],
        now,
        hasLoadedData: true,
      );
    }
    return (
      greetingText: greetingText,
      subtitleText: subtitleText,
      subtitleMode: subtitleMode,
      isFunFactMode: isFunFactMode,
      activeAcctKey: activeAcctKey,
    );
  }

  Widget _buildGreetingTitleColumn(
    ThemeData theme,
    ColorScheme scheme,
    UserProfilePrefs activePrefs, {
    required String greetingText,
    required String? subtitleText,
    required GreetingSubtitleMode subtitleMode,
    required bool isFunFactMode,
    bool compactLandscape = false,
  }) {
    final isMin = activePrefs.minimalistModeEnabled;
    final isMommy = activePrefs.devMommyModeEnabled;
    final allowMultilineGreeting = isMommy;
    final greetingStyle = ((isMin || compactLandscape)
            ? theme.textTheme.titleSmall
            : theme.textTheme.titleMedium)
        ?.copyWith(
      fontSize: allowMultilineGreeting
          ? (compactLandscape ? 13.5 : (isMin ? 14.0 : 15.0))
          : (compactLandscape ? 16.0 : null),
      height: allowMultilineGreeting ? 1.22 : null,
      fontWeight: FontWeight.w900,
      color: scheme.onSurface,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (allowMultilineGreeting)
          Text(
            greetingText,
            key: const ValueKey<String>('home-greeting-multiline-text'),
            style: greetingStyle,
            softWrap: true,
            maxLines: compactLandscape ? 2 : 3,
            overflow: TextOverflow.fade,
          )
        else
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              greetingText,
              style: greetingStyle,
              maxLines: 1,
            ),
          ),
        if (!isMin && subtitleText != null) ...[
          const SizedBox(height: 2),
          Builder(
            builder: (subCtx) {
              final textWidget = Text(
                subtitleText,
                key: ValueKey<String>(
                  'home-greeting-subtitle-${subtitleMode.id}-$_funFactEpoch-$subtitleText',
                ),
                style: theme.textTheme.labelMedium?.copyWith(
                  fontSize: (isFunFactMode || isMommy) ? 12.0 : null,
                  height: (isFunFactMode || isMommy) ? 1.24 : null,
                  color: scheme.onSurface.withValues(alpha: 0.66),
                ),
                softWrap: true,
                maxLines: isMommy ? 3 : (isFunFactMode ? 2 : 1),
                overflow: isMommy ? TextOverflow.fade : TextOverflow.ellipsis,
              );
              final animated = AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                layoutBuilder: (currentChild, previousChildren) => Stack(
                  alignment: Alignment.centerLeft,
                  children: <Widget>[
                    ...previousChildren,
                    if (currentChild != null) currentChild,
                  ],
                ),
                child: textWidget,
              );
              if (!isFunFactMode) return animated;
              return GestureDetector(
                key: const ValueKey<String>('home-fun-fact-tap-target'),
                behavior: HitTestBehavior.opaque,
                onTap: () => _openFunFactPopup(activePrefs, subtitleText),
                onLongPress: () => _openFunFactPopup(activePrefs, subtitleText),
                child: animated,
              );
            },
          ),
        ],
      ],
    );
  }

  bool _isNewYearFireworksActive(UserProfilePrefs activePrefs) {
    return (NewYearFireworksOverlay.autoSeasonEnabled &&
            NewYearFireworksOverlay.isFireworksSeason(_now())) ||
        activePrefs.devHomeCardPreviewMode == 'new_year';
  }

  Widget _buildHomeScaffold(BuildContext context, UserProfilePrefs activePrefs) {
    final navTabs = activePrefs.bottomNavDestinations;
    _syncNavDestinations(navTabs);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final student = _data?.student;
    final timetableTabIdx = navTabs.indexOf(BottomNavDestination.timetable);
    final hideChromeForLandscapeTimetable = _isImmersiveWeeklyMode &&
        timetableTabIdx >= 0 &&
        _selectedIndex == timetableTabIdx;
    final isLandscape = OledTheme.isLandscapeLayout(context);
    final useLandscapeRail = isLandscape && !hideChromeForLandscapeTimetable;
    final hideAppBarForLandscapeHome =
        useLandscapeRail && _activeDestination == BottomNavDestination.home;
    final hideTopAppBar =
        hideChromeForLandscapeTimetable || hideAppBarForLandscapeHome;

    final headerInfo = _resolveHomeHeaderInfo(activePrefs);
    final hasAmbientBackdrop = ChristmasAndBackgroundOverlay.hasAmbientBackdrop(
      context,
      activePrefs,
    );
    final showHomeFireworks = _isNewYearFireworksActive(activePrefs) &&
        _activeDestination == BottomNavDestination.home;
    final transparentScaffold = hasAmbientBackdrop;
    final isMin = activePrefs.minimalistModeEnabled;
    final isMommyHeader = activePrefs.devMommyModeEnabled;
    final baseAppBarHeight = isMommyHeader
        ? (isMin
            ? 64.0
            : (headerInfo.subtitleText == null ? 74.0 : 96.0))
        : (isMin
            ? 46.0
            : (headerInfo.isFunFactMode
                ? 70.0
                : (headerInfo.subtitleText == null ? 52.0 : 58.0)));
    final appBarHeight = useLandscapeRail
        ? math.min(baseAppBarHeight, isMin ? 44.0 : (isMommyHeader ? 62.0 : 48.0))
        : baseAppBarHeight;

    return PopScope(
      canPop: _selectedIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _pauseBackgroundWorkForExit();
          return;
        }
        if (_selectedIndex != 0) {
          _selectBottomTab(0);
        }
      },
      child: ChristmasAndBackgroundOverlay(
        prefs: activePrefs,
        child: Scaffold(
          backgroundColor: transparentScaffold ? Colors.transparent : null,
          extendBody: !hideChromeForLandscapeTimetable && !useLandscapeRail,
          appBar: hideTopAppBar
              ? null
              : AppBar(
                  backgroundColor:
                      transparentScaffold ? Colors.transparent : null,
                  surfaceTintColor: Colors.transparent,
                  scrolledUnderElevation: 0,
                  toolbarHeight: appBarHeight,
                  title: _buildGreetingTitleColumn(
                    theme,
                    scheme,
                    activePrefs,
                    greetingText: headerInfo.greetingText,
                    subtitleText: headerInfo.subtitleText,
                    subtitleMode: headerInfo.subtitleMode,
                    isFunFactMode: headerInfo.isFunFactMode,
                    compactLandscape: useLandscapeRail,
                  ),
                  actions: (!isIOSPlatform &&
                          TintaLiquidGlassManager.isRealGlassActive(activePrefs))
                      ? [
                          ListenableBuilder(
                            listenable:
                                TintaLiquidGlassManager.glassRebindRevision,
                            builder: (context, child) => KeyedSubtree(
                              key: ValueKey<int>(
                                TintaLiquidGlassManager
                                    .glassRebindRevision.value,
                              ),
                              child: child!,
                            ),
                            child: lgw.GlassBackdropGroup(
                              child: StaticFrameBackdropBoundary(
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _buildTopBarStreakBadge(
                                      theme,
                                      scheme,
                                      headerInfo.activeAcctKey,
                                    ),
                                    Builder(
                                      builder: (avatarCtx) =>
                                          ProfileTopBarAvatar(
                                        prefs: activePrefs,
                                        accountKey: headerInfo.activeAcctKey,
                                        heroTag:
                                            '${_activeTabHeroPrefix}_profile_avatar_hero',
                                        onTap: () =>
                                            _openProfileAndSettingsModal(
                                          avatarCtx,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ]
                      : [
                          _buildTopBarStreakBadge(
                            theme,
                            scheme,
                            headerInfo.activeAcctKey,
                          ),
                          Builder(
                            builder: (avatarCtx) => ProfileTopBarAvatar(
                              prefs: activePrefs,
                              accountKey: headerInfo.activeAcctKey,
                              heroTag:
                                  '${_activeTabHeroPrefix}_profile_avatar_hero',
                              onTap: () =>
                                  _openProfileAndSettingsModal(avatarCtx),
                            ),
                          ),
                        ],
                ),
          body: Builder(
            builder: (bodyCtx) {
              final mediaPad = MediaQuery.paddingOf(bodyCtx);
              final mediaBottom = mediaPad.bottom;
              final isRealGlass =
                  TintaLiquidGlassManager.isRealGlassActive(activePrefs);
              final bottomFade = (hideChromeForLandscapeTimetable ||
                      useLandscapeRail ||
                      isRealGlass ||
                      isIOSPlatform)
                  ? 0.0
                  : ((isAndroidPlatform ? 98.0 : 88.0) + mediaBottom * 0.35);
              final isTimetableTab = _selectedIndex == _timetableTabIndex;
              final topScrimHeight = hideChromeForLandscapeTimetable
                  ? 0.0
                  : (hideTopAppBar
                      ? mediaPad.top + 36.0
                      : (isTimetableTab ? 0.0 : 28.0));
              final useIosHomeSliverFade = isIOSPlatform &&
                  !useLandscapeRail &&
                  _activeDestination == BottomNavDestination.home &&
                  !(_isLoading && _data == null);
              final scrollContent = VerticalScrollEdgeFades(
                prefs: activePrefs,
                topHeaderHeight: 0.0,
                topFeatherHeight: 0.0,
                bottomFadeHeight: bottomFade,
                scrollDrivenTopFeather: false,
                child: ValueListenableBuilder<double>(
                  valueListenable: _topScrimOpacityNotifier,
                  child: _buildKeepAliveTabStack(
                    theme,
                    scheme,
                    student,
                    activePrefs,
                  ),
                  builder: (_, scrimOpacity, child) => TopScrollAlphaFadeMask(
                    key: const ValueKey<String>('home-top-edge-fade-scrim'),
                    fadeFactor: (topScrimHeight > 0.5 &&
                            !useIosHomeSliverFade &&
                            !isIOSPlatform)
                        ? scrimOpacity
                        : 0.0,
                    dissolveHeight: 28.0,
                    solidHeight: hideTopAppBar ? mediaPad.top * 0.55 : 0.0,
                    child: child!,
                  ),
                ),
              );
              final fireworksOverlay = Positioned(
                key: const ValueKey<String>('home-fireworks-top-anchor'),
                top: 0,
                left: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  child: ClipRect(
                    child: LayoutBuilder(
                      builder: (fwCtx, fwConstraints) {
                        final viewportH = fwConstraints.maxHeight.isFinite &&
                                fwConstraints.maxHeight > 0
                            ? fwConstraints.maxHeight
                            : MediaQuery.sizeOf(fwCtx).height;
                        return ValueListenableBuilder<double>(
                          valueListenable: _homeScrollOffsetNotifier,
                          child: NewYearFireworksOverlay(
                            enabled: showHomeFireworks,
                            inBackground: false,
                            pausedListenable: _homeRoutePaused,
                            resumeEpochListenable: _homeRouteResumeEpoch,
                          ),
                          builder: (_, scrollOffset, fwChild) {
                            final clampedOffset =
                                scrollOffset.clamp(-240.0, viewportH);
                            final isOffscreen = scrollOffset >= viewportH;
                            return Offstage(
                              offstage: isOffscreen,
                              child: Transform.translate(
                                key: const ValueKey<String>(
                                  'home-fireworks-scroll-translate',
                                ),
                                offset: Offset(0.0, -clampedOffset),
                                child: fwChild,
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ),
              );
              final contentSlot = KeyedSubtree(
                key: const ValueKey<String>('home-scaffold-body-slot'),
                child: scrollContent,
              );
              if (useLandscapeRail) {
                return Row(
                  key: const ValueKey<String>('landscape-root-split'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildLandscapeNavigationRail(theme, scheme),
                    Expanded(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          contentSlot,
                          fireworksOverlay,
                        ],
                      ),
                    ),
                  ],
                );
              }
              if (isIOSPlatform && !hideChromeForLandscapeTimetable) {
                const iosTabContentHeight = 54.0;
                final iosTabTotalHeight = iosTabContentHeight + mediaBottom;
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    contentSlot,
                    fireworksOverlay,
                    Positioned(
                      key: const ValueKey<String>(
                        'ios-bottom-nav-positioned',
                      ),
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: iosTabTotalHeight,
                      child: _buildMinimalistFloatingDock(theme, scheme),
                    ),
                  ],
                );
              }
              return Stack(
                fit: StackFit.expand,
                children: [
                  contentSlot,
                  fireworksOverlay,
                ],
              );
            },
          ),
          bottomNavigationBar: (hideChromeForLandscapeTimetable ||
                  useLandscapeRail ||
                  isIOSPlatform)
              ? null
              : _buildMinimalistFloatingDock(theme, scheme),
        ),
      ),
    );
  }

  Widget _buildKeepAliveTabStack(
    ThemeData theme,
    ColorScheme scheme,
    Student? student,
    UserProfilePrefs activePrefs,
  ) {
    final navTabs = activePrefs.bottomNavDestinations;
    Widget buildDestinationTab(BottomNavDestination dest, int tabIdx) {
      final isActive = _selectedIndex == tabIdx;
      switch (dest) {
        case BottomNavDestination.home:
          return _KeepAliveTabWrapper(
            key: const PageStorageKey<String>('tab-home'),
            child: _buildHomeTab(theme, scheme),
          );
        case BottomNavDestination.grades:
          return GradesScreen(
            key: const PageStorageKey<String>('tab-grades'),
            allGrades: _data?.allGrades ?? const <Grade>[],
            omissions: _data?.omissions ?? const <Omission>[],
            classAveragesBySubject:
                _data?.classAveragesBySubject ?? const <String, double>{},
            accountKey: TokenStorageService.accountKeyForSession(_session),
            prefs: activePrefs,
            onPrefsChanged: widget.onPrefsChanged,
            onRefresh: _loadDashboard,
            isActiveTab: isActive,
            entranceEpoch: _tabSwitchEpoch,
          );
        case BottomNavDestination.timetable:
          return TimetableScreen(
            key: const PageStorageKey<String>('tab-timetable'),
            session: _session,
            kretaClient: widget.kretaClient,
            initialTodaysLessons: _data?.todaysLessons ?? const <Lesson>[],
            homeworks: _data?.homeworks ?? const <Homework>[],
            tests: _data?.tests ?? const <Test>[],
            omissions: _data?.omissions ?? const <Omission>[],
            prefs: activePrefs,
            onPrefsChanged: widget.onPrefsChanged,
            onImmersiveWeeklyModeChanged: (immersive) {
              if (mounted && _isImmersiveWeeklyMode != immersive) {
                setState(() => _isImmersiveWeeklyMode = immersive);
              }
            },
            isActiveTab: isActive,
            entranceEpoch: _tabSwitchEpoch,
            clock: widget.clock,
          );
        case BottomNavDestination.absences:
          return MoreScreen(
            key: const PageStorageKey<String>('tab-more'),
            session: _session,
            student: student,
            kretaClient: widget.kretaClient,
            dashboardData: _data,
            initialOmissions: _data?.omissions ?? const <Omission>[],
            initialMessages:
                _messagesOverride ?? _data?.messages ?? const <KretaMessage>[],
            prefs: activePrefs,
            onPrefsChanged: widget.onPrefsChanged,
            onLogout: widget.onLogout,
            isActiveTab: isActive,
            onMessagesChanged: (updated) {
              if (mounted) {
                setState(() => _messagesOverride = updated);
              }
            },
          );
        case BottomNavDestination.messages:
          return MoreScreen(
            key: const PageStorageKey<String>('tab-messages'),
            session: _session,
            student: student,
            kretaClient: widget.kretaClient,
            dashboardData: _data,
            initialOmissions: _data?.omissions ?? const <Omission>[],
            initialMessages:
                _messagesOverride ?? _data?.messages ?? const <KretaMessage>[],
            prefs: activePrefs,
            onPrefsChanged: widget.onPrefsChanged,
            onLogout: widget.onLogout,
            messagesOnly: true,
            isActiveTab: isActive,
            onMessagesChanged: (updated) {
              if (mounted) {
                setState(() => _messagesOverride = updated);
              }
            },
          );
        case BottomNavDestination.homeworks:
          return _KeepAliveTabWrapper(
            key: const PageStorageKey<String>('tab-homeworks'),
            child: _buildDedicatedHomeworksTab(theme, scheme),
          );
        case BottomNavDestination.scholarship:
          return _KeepAliveTabWrapper(
            key: const PageStorageKey<String>('tab-scholarship'),
            child: ScholarshipCalculatorTab(
              allGrades: _data?.allGrades ?? const <Grade>[],
              prefs: activePrefs,
              onPrefsChanged: widget.onPrefsChanged,
              onRefresh: _loadDashboard,
            ),
          );
      }
    }

    final tabs = <Widget>[
      for (int i = 0; i < navTabs.length; i++)
        NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (n.metrics.axis == Axis.vertical && n.depth == 0) {
              _updateTabScrollOffset(i, n.metrics.pixels);
            }
            return false;
          },
          child: NativeIosTabVisibilityScope(
            isVisible: _selectedIndex == i,
            child: HeroMode(
              enabled: _selectedIndex == i,
              child: buildDestinationTab(navTabs[i], i),
            ),
          ),
        ),
    ];

    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(overscroll: false),
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.axis == Axis.vertical) {
            if (n is ScrollStartNotification) {
              _setBackdropScrollMotionActive(true);
            } else if (n is ScrollEndNotification ||
                (n is UserScrollNotification &&
                    n.direction == ScrollDirection.idle)) {
              _setBackdropScrollMotionActive(false);
            }
          }
          if (n.depth == 0 && n.metrics.axis == Axis.horizontal) {
            if (n is ScrollStartNotification) {
              _setMainTabSwipeActive(true);
            } else if (n is ScrollEndNotification) {
              _setMainTabSwipeActive(false);
            }
          }
          return false;
        },
        child: KeyedSubtree(
          key: _tabStackHostKey,
          child: RepaintBoundary(
            key: const ValueKey<String>('home-tab-content-boundary'),
            child: PageView(
              key: const ValueKey<String>('main-tabs-pageview'),
              controller: _tabPageController,
              physics: const NeverScrollableScrollPhysics(),
              onPageChanged: (idx) {
                if (_isProgrammaticTabSwitch &&
                    _programmaticTargetTabIndex != null &&
                    idx != _programmaticTargetTabIndex) {
                  return;
                }
                if (_selectedIndex == idx ||
                    idx < 0 ||
                    idx >= navTabs.length) {
                  return;
                }
                HapticFeedback.selectionClick();
                setState(() {
                  if (_timetableTabIndex >= 0 &&
                      _selectedIndex == _timetableTabIndex &&
                      idx != _timetableTabIndex) {
                    _isImmersiveWeeklyMode = false;
                  }
                  _selectedIndex = idx;
                  _selectedIndexNotifier.value = idx;
                  _activeDestination = navTabs[idx];
                });
                _syncTopScrimOpacityForTab(idx);
                widget.onTabChanged?.call(idx);
              },
              children: tabs,
            ),
          ),
        ),
      ),
    );
  }

  /// Floating bottom dock with frosted liquid glass (`BackdropFilter` blur +
  /// translucent tint + 1px specular border) when Settings Liquid Glass is ON
  /// or clean opaque Material 3 container (`secondaryContainer` pill) when OFF,
  /// paired with dual-mode 2D liquid spring / M3 cubic sliding physics.
  Widget _buildMinimalistFloatingDock(ThemeData theme, ColorScheme scheme) {
    final isDark = theme.brightness == Brightness.dark;
    final liquidGlass = _activePrefs.liquidGlassEnabled;
    final activeIconColor = liquidGlass
        ? (isDark
            ? Colors.white
            : OledTheme.semanticForeground(scheme.primary, Brightness.light))
        : scheme.onSecondaryContainer;
    final inactiveIconColor = liquidGlass
        ? (isDark
            ? Colors.white.withValues(alpha: 0.72)
            : const Color(0xFF64748B))
        : scheme.onSurfaceVariant;

    final navTabs = _navDestinations;
    final selectedIdx = _selectedIndex.clamp(0, navTabs.length - 1);

    final isMin = _activePrefs.minimalistModeEnabled;
    final isChristmasDark = _activePrefs.christmasModeEnabled &&
        isDark &&
        !_activePrefs.uwuModeEnabled &&
        !_activePrefs.customSkinConfig.enabled;
    final dockHeight = isAndroidPlatform ? 68.0 : 58.0;
    final dockIconSize = isAndroidPlatform
        ? (isMin ? 24.0 : 26.0)
        : (isMin ? 20.0 : 21.0);
    final screenWidth = MediaQuery.sizeOf(context).width;
    final horizontalEdgeMargin = isAndroidPlatform ? 24.0 : 12.0;
    final maxAllowedDockWidth = math.max(
      120.0,
      screenWidth - (horizontalEdgeMargin * 2),
    );
    final dockInset = isAndroidPlatform ? 7.0 : 6.0;
    const slotWidth = 64.0;
    final dockWidth = isAndroidPlatform
        ? math.min(maxAllowedDockWidth, 520.0)
        : ((navTabs.length * slotWidth) + (dockInset * 2))
            .clamp(120.0, maxAllowedDockWidth)
            .toDouble();
    final dynamicHorizontalMargin = ((screenWidth - dockWidth) / 2.0).clamp(
      isAndroidPlatform ? 24.0 : 16.0,
      screenWidth * 0.35,
    );
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final dockBottomPadding = isIOSPlatform
        ? (bottomInset > 0 ? (bottomInset - 14.0).clamp(8.0, 40.0) : 10.0)
        : (bottomInset + (isMin ? 8.0 : 12.0));
    final actionableUnexcused =
        OmissionsSummary.actionableUnexcused(_data?.omissions ?? const <Omission>[]);
    final hasUnexcusedOmissions = actionableUnexcused.isNotEmpty;
    final hasPendingExcuse =
        actionableUnexcused.any(OmissionsSummary.isPendingExcuse);
    final omissionsDotColor = hasPendingExcuse
        ? OledTheme.omissionPendingOrangeColor(theme.brightness)
        : OledTheme.omissionUnexcusedRedColor(theme.brightness);
    final hasUnreadMessages = _unreadMessagesCount > 0;
    const messagesDotColor = Color(0xFFFF5252);

    bool hasBadgeFor(BottomNavDestination dest) =>
        (dest == BottomNavDestination.absences && hasUnexcusedOmissions) ||
        (dest == BottomNavDestination.messages && hasUnreadMessages);

    Color badgeColorFor(BottomNavDestination dest) =>
        dest == BottomNavDestination.messages
            ? messagesDotColor
            : omissionsDotColor;

    Widget wrapWithLongPressCustomizer(Widget dock) {
      return Listener(
        key: const ValueKey<String>('bottom-nav-customizer-longpress-guard'),
        behavior: HitTestBehavior.translucent,
        onPointerDown: (event) {
          if (_dockLongPressPointer != null) return;
          _dockLongPressPointer = event.pointer;
          _dockLongPressDownPos = event.position;
          _dockLongPressTimer?.cancel();
          _dockLongPressTimer = Timer(const Duration(milliseconds: 550), () {
            if (!mounted) return;
            _cancelDockLongPress();
            HapticFeedback.mediumImpact();
            _openBottomNavCustomizer();
          });
        },
        onPointerMove: (event) {
          if (event.pointer != _dockLongPressPointer ||
              _dockLongPressDownPos == null) {
            return;
          }
          if ((event.position - _dockLongPressDownPos!).distance > 12.0) {
            _cancelDockLongPress();
          }
        },
        onPointerUp: (event) {
          if (event.pointer == _dockLongPressPointer) {
            _cancelDockLongPress();
          }
        },
        onPointerCancel: (event) {
          if (event.pointer == _dockLongPressPointer) {
            _cancelDockLongPress();
          }
        },
        child: dock,
      );
    }

    if (isIOSPlatform) {
      const iosTabContentHeight = 54.0;
      final iosTabTotalHeight = iosTabContentHeight + bottomInset;
      return wrapWithLongPressCustomizer(
        RepaintBoundary(
          child: SizedBox(
            width: double.infinity,
            height: iosTabTotalHeight,
            child: NativeIosGlassTabBar(
              key: const ValueKey<String>('native-ios-bottom-nav-bar'),
              selectedIndex: selectedIdx,
              onTabSelected: _selectBottomTab,
              height: iosTabTotalHeight,
              contentHeight: iosTabContentHeight,
              isMinimalist: isMin,
              tabs: [
                for (final dest in navTabs)
                  NativeIosGlassTabItem(
                    title: uwu(dest.label),
                    sfSymbol: sfSymbolForMaterialIcon(dest.selectedIcon),
                    selectedSfSymbol:
                        sfSymbolForMaterialIcon(dest.selectedIcon),
                    hasBadge: hasBadgeFor(dest),
                    badgeColor: badgeColorFor(dest),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    if (TintaLiquidGlassManager.isRealGlassActive(_activePrefs)) {
      Widget buildRealGlassTabIcon(
        IconData iconData,
        BottomNavDestination dest,
      ) {
        final iconWidget = Icon(iconData, size: dockIconSize);
        if (hasBadgeFor(dest)) {
          return Stack(
            clipBehavior: Clip.none,
            children: [
              iconWidget,
              Positioned(
                top: -2,
                right: -4,
                child: Container(
                  key: ValueKey<String>('bottom-nav-${dest.id}-dot'),
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: badgeColorFor(dest),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isDark ? Colors.black : Colors.white,
                      width: 1.4,
                    ),
                  ),
                ),
              ),
            ],
          );
        }
        return iconWidget;
      }

      return wrapWithLongPressCustomizer(
        ListenableBuilder(
          listenable: TintaLiquidGlassManager.glassBoxListenable,
          builder: (context, _) {
            final enableBlend = RealLiquidGlassTheme.resolveEnableBlend();
            final rebindRev =
                TintaLiquidGlassManager.glassRebindRevision.value;
            return StaticFrameBackdropBoundary(
              child: KeyedSubtree(
                key: ValueKey<int>(rebindRev),
                child: lgw.GlassTabBar.bottom(
                  key: const ValueKey<String>('real-glass-bottom-nav-bar'),
                  selectedIndex: selectedIdx,
                  onTabSelected: _selectBottomTab,
                  horizontalPadding: dynamicHorizontalMargin,
                  verticalPadding: dockBottomPadding,
                  barHeight: dockHeight,
                  barBorderRadius: isMin
                      ? (isAndroidPlatform ? 19 : 16)
                      : (isAndroidPlatform ? 34 : 32),
                  iconSize: dockIconSize,
                  selectedIconColor: activeIconColor,
                  unselectedIconColor: inactiveIconColor,
                  magnification: RealLiquidGlassTheme.tabMagnification,
                  indicatorLens: RealLiquidGlassTheme.tabBarLensOptics,
                  indicatorPinchStrength:
                      RealLiquidGlassTheme.indicatorPinchStrength,
                  innerBlur: RealLiquidGlassTheme.resolveInnerBlur(),
                  enableBlend: enableBlend,
                  blendAmount: enableBlend ? 10.0 : 0.0,
                  indicatorColor: RealLiquidGlassTheme.restingIndicatorColor(
                    theme.brightness,
                  ),
                  settings: RealLiquidGlassTheme.trackSettings(
                    brightness: theme.brightness,
                  ),
                  indicatorSettings: RealLiquidGlassTheme.indicatorSettings(
                    brightness: theme.brightness,
                  ),
                  quality: RealLiquidGlassTheme.resolveQuality(),
                  backgroundQuality:
                      RealLiquidGlassTheme.resolveBackgroundQuality(),
                  tabs: [
                    for (final dest in navTabs)
                      lgw.GlassTab(
                        icon: buildRealGlassTabIcon(dest.icon, dest),
                        activeIcon:
                            buildRealGlassTabIcon(dest.selectedIcon, dest),
                        semanticLabel: uwu(dest.label),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      );
    }

    // Concentric floating capsule (height 58/68, radius 29/34, padding 6/7) so
    // the active indicator pill fills the exact inner slot dimensions with
    // identical spacing on all 4 edges.
    final dockOuterRadius = dockHeight / 2.0;
    final trackHeight = dockHeight - dockInset * 2;
    final innerSlotWidth = (dockWidth - dockInset * 2) / navTabs.length;
    final indicatorWidth = innerSlotWidth;
    final indicatorHeight = trackHeight;
    final pillRadius = trackHeight / 2.0;
    final dockRadius = BorderRadius.circular(dockOuterRadius);
    final dockBorderColor = isDark
        ? (isChristmasDark
            ? OledTheme.christmasFrostHairlineDark
            : OledTheme.navBorderDark)
        : Colors.black.withValues(alpha: 0.08);
    return wrapWithLongPressCustomizer(
      Align(
        alignment: Alignment.bottomCenter,
        heightFactor: 1.0,
        child: RepaintBoundary(
          key: const ValueKey<String>('floating-bottom-nav-blur-shell'),
          child: Padding(
            padding: EdgeInsets.only(bottom: dockBottomPadding),
            child: SizedBox(
              width: dockWidth,
              height: dockHeight,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  borderRadius: dockRadius,
                  border: Border.all(
                    color: dockBorderColor,
                    width: 1.0,
                  ),
                ),
                child: LiquidGlassSurface(
                  key: const ValueKey<String>('floating-bottom-nav-glass'),
                  prefs: _activePrefs,
                  isDockStyle: true,
                  borderRadius: dockRadius,
                  solidColor: isDark
                      ? OledTheme.navSurfaceDark.withValues(alpha: 0.94)
                      : Colors.white,
                  glassTintColor: isDark
                      ? OledTheme.navSurfaceDark.withValues(alpha: 0.78)
                      : Colors.white.withValues(alpha: 0.86),
                  border: const Border.fromBorderSide(BorderSide.none),
                  padding: EdgeInsets.all(dockInset),
                  child: ValueListenableBuilder<int>(
              valueListenable: _selectedIndexNotifier,
              builder: (context, liveIdx, _) {
                final clampedIdx = liveIdx.clamp(0, navTabs.length - 1);
                final bubblePhysics = _activePrefs.effectiveBubblePhysicsEnabled;
                return LiquidSpringPillTrack(
                  itemCount: navTabs.length,
                  selectedIndex: clampedIdx,
                  height: trackHeight,
                  pillWidth: indicatorWidth,
                  pillHeight: indicatorHeight,
                  liquidGlassEnabled: liquidGlass,
                  bubblePhysicsEnabled: bubblePhysics,
                  pressScale: bubblePhysics ? 1.04 : 1.0,
                  clampToTrackBounds: true,
                  softFluidPhysics: true,
                  clipBehavior: Clip.none,
                  clipBorderRadius: bubblePhysics
                      ? null
                      : BorderRadius.all(
                          Radius.circular(pillRadius),
                        ),
                  onSelected: _selectBottomTab,
                  pillBuilder: (context, _) => liquidGlass
                      ? LiquidGlassPillSurface(
                          pressProgress: 0.0,
                          borderRadius: BorderRadius.all(
                            Radius.circular(pillRadius),
                          ),
                        )
                      : Material3TonalPillSurface(
                          borderRadius: BorderRadius.all(
                            Radius.circular(pillRadius),
                          ),
                        ),
                  interactivePillBuilder: liquidGlass
                      ? (context, _, pressProgress) => LiquidGlassPillSurface(
                            pressProgress: pressProgress,
                            borderRadius: BorderRadius.all(
                              Radius.circular(pillRadius),
                            ),
                          )
                      : null,
                  itemBuilder: (context, idx, activeProgress) {
                    final dest = navTabs[idx];
                    final isSelected = clampedIdx == idx;
                    final iconColor = Color.lerp(
                      inactiveIconColor,
                      activeIconColor,
                      activeProgress,
                    )!;
                    final navLabel = uwuLabel(
                      dest.label,
                      enabled: _activePrefs.uwuModeEnabled,
                    );
                    return Semantics(
                      label: navLabel,
                      selected: isSelected,
                      button: true,
                      child: Tooltip(
                        message: navLabel,
                        triggerMode: TooltipTriggerMode.manual,
                        child: SizedBox(
                          height: trackHeight,
                          child: Center(
                            child: IconTheme(
                              data: IconThemeData(
                                color: iconColor,
                                size: dockIconSize,
                              ),
                              child: Stack(
                                clipBehavior: Clip.none,
                                alignment: Alignment.center,
                                children: [
                                  AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 160),
                                    child: Icon(
                                      isSelected ? dest.selectedIcon : dest.icon,
                                      key: ValueKey<String>(
                                        'dock-${dest.id}-$idx-$isSelected-$isDark',
                                      ),
                                      size: dockIconSize,
                                      color: iconColor,
                                    ),
                                  ),
                                  if (hasBadgeFor(dest))
                                    Positioned(
                                      top: -2,
                                      right: -3,
                                      child: Container(
                                        key: dest == BottomNavDestination.absences
                                            ? const ValueKey<String>(
                                                'bottom-nav-absences-dot',
                                              )
                                            : ValueKey<String>(
                                                'bottom-nav-${dest.id}-dot',
                                              ),
                                        width: isMin ? 7 : 8,
                                        height: isMin ? 7 : 8,
                                        decoration: BoxDecoration(
                                          color: badgeColorFor(dest),
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: isDark
                                                ? OledTheme.navSurfaceDark
                                                : Colors.white,
                                            width: 1.2,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLandscapeNavigationRail(ThemeData theme, ColorScheme scheme) {
    final isDark = theme.brightness == Brightness.dark;
    final liquidGlass = _activePrefs.liquidGlassEnabled;
    final activeIconColor = liquidGlass
        ? (isDark
            ? Colors.white
            : OledTheme.semanticForeground(scheme.primary, Brightness.light))
        : scheme.onSecondaryContainer;
    final inactiveIconColor = liquidGlass
        ? (isDark
            ? Colors.white.withValues(alpha: 0.72)
            : const Color(0xFF64748B))
        : scheme.onSurfaceVariant;
    final navTabs = _navDestinations;
    final isMin = _activePrefs.minimalistModeEnabled;
    final isChristmasDark = _activePrefs.christmasModeEnabled &&
        isDark &&
        !_activePrefs.uwuModeEnabled &&
        !_activePrefs.customSkinConfig.enabled;
    final dockIconSize = isMin ? 20.0 : 21.0;

    final actionableUnexcused = OmissionsSummary.actionableUnexcused(
      _data?.omissions ?? const <Omission>[],
    );
    final hasUnexcusedOmissions = actionableUnexcused.isNotEmpty;
    final hasPendingExcuse =
        actionableUnexcused.any(OmissionsSummary.isPendingExcuse);
    final omissionsDotColor = hasPendingExcuse
        ? OledTheme.omissionPendingOrangeColor(theme.brightness)
        : OledTheme.omissionUnexcusedRedColor(theme.brightness);
    final hasUnreadMessages = _unreadMessagesCount > 0;
    const messagesDotColor = Color(0xFFFF5252);

    bool hasBadgeFor(BottomNavDestination dest) =>
        (dest == BottomNavDestination.absences && hasUnexcusedOmissions) ||
        (dest == BottomNavDestination.messages && hasUnreadMessages);

    Color badgeColorFor(BottomNavDestination dest) =>
        dest == BottomNavDestination.messages
            ? messagesDotColor
            : omissionsDotColor;

    final leftInset = math.max(10.0, MediaQuery.paddingOf(context).left + 8.0);
    const railWidth = 56.0;
    const railInset = 4.0;
    const pillExtent = 48.0; // 56 - 4*2 = 48x48 active capsule
    const railBorderRadius = BorderRadius.all(Radius.circular(999.0));
    final railBorderColor = isDark
        ? (isChristmasDark
            ? OledTheme.christmasFrostHairlineDark
            : OledTheme.navBorderDark)
        : Colors.black.withValues(alpha: 0.08);

    return Listener(
      key: const ValueKey<String>('landscape-nav-customizer-longpress-guard'),
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if (_dockLongPressPointer != null) return;
        _dockLongPressPointer = event.pointer;
        _dockLongPressDownPos = event.position;
        _dockLongPressTimer?.cancel();
        _dockLongPressTimer = Timer(const Duration(milliseconds: 550), () {
          if (!mounted) return;
          _cancelDockLongPress();
          HapticFeedback.mediumImpact();
          _openBottomNavCustomizer();
        });
      },
      onPointerMove: (event) {
        if (event.pointer != _dockLongPressPointer ||
            _dockLongPressDownPos == null) {
          return;
        }
        if ((event.position - _dockLongPressDownPos!).distance > 12.0) {
          _cancelDockLongPress();
        }
      },
      onPointerUp: (event) {
        if (event.pointer == _dockLongPressPointer) {
          _cancelDockLongPress();
        }
      },
      onPointerCancel: (event) {
        if (event.pointer == _dockLongPressPointer) {
          _cancelDockLongPress();
        }
      },
      child: Padding(
        padding: EdgeInsets.fromLTRB(leftInset, 10.0, 4.0, 10.0),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxHeight =
                math.max(120.0, constraints.maxHeight - railInset * 2);
            final slotHeight = math.min(
              pillExtent,
              maxHeight / math.max(1, navTabs.length),
            );
            final totalHeight = navTabs.length * slotHeight + railInset * 2;
            return Center(
              child: RepaintBoundary(
                key: const ValueKey<String>('landscape-nav-rail-shell'),
                child: SizedBox(
                  key: const ValueKey<String>('landscape-floating-nav-rail'),
                  width: railWidth,
                  height: totalHeight,
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      borderRadius: railBorderRadius,
                      border: Border.all(
                        color: railBorderColor,
                        width: 1.0,
                      ),
                    ),
                    child: LiquidGlassSurface(
                      key: const ValueKey<String>('landscape-nav-rail-glass'),
                      prefs: _activePrefs,
                      isDockStyle: true,
                      borderRadius: railBorderRadius,
                      solidColor: isDark
                          ? OledTheme.navSurfaceDark.withValues(alpha: 0.94)
                          : Colors.white,
                      glassTintColor: isDark
                          ? OledTheme.navSurfaceDark.withValues(alpha: 0.78)
                          : Colors.white.withValues(alpha: 0.86),
                      border: const Border.fromBorderSide(BorderSide.none),
                      padding: const EdgeInsets.all(railInset),
                      child: ValueListenableBuilder<int>(
                        valueListenable: _selectedIndexNotifier,
                        builder: (context, liveIdx, _) {
                          final clampedIdx =
                              liveIdx.clamp(0, navTabs.length - 1);
                          return Stack(
                            children: [
                              AnimatedPositioned(
                                duration: const Duration(milliseconds: 220),
                                curve: Curves.easeOutCubic,
                                top: clampedIdx * slotHeight,
                                left: 0.0,
                                width: pillExtent,
                                height: slotHeight,
                                child: IgnorePointer(
                                  child: liquidGlass
                                      ? const LiquidGlassPillSurface(
                                          pressProgress: 0.0,
                                          borderRadius: railBorderRadius,
                                        )
                                      : const Material3TonalPillSurface(
                                          borderRadius: railBorderRadius,
                                        ),
                                ),
                              ),
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  for (int idx = 0;
                                      idx < navTabs.length;
                                      idx++)
                                    _buildLandscapeRailSlot(
                                      dest: navTabs[idx],
                                      idx: idx,
                                      isSelected: clampedIdx == idx,
                                      isDark: isDark,
                                      slotHeight: slotHeight,
                                      iconSize: dockIconSize,
                                      activeIconColor: activeIconColor,
                                      inactiveIconColor: inactiveIconColor,
                                      hasBadge: hasBadgeFor(navTabs[idx]),
                                      badgeColor: badgeColorFor(navTabs[idx]),
                                      uwuLabelFn: (s) => uwuLabel(
                                        s,
                                        enabled: _activePrefs.uwuModeEnabled,
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildLandscapeRailSlot({
    required BottomNavDestination dest,
    required int idx,
    required bool isSelected,
    required bool isDark,
    required double slotHeight,
    required double iconSize,
    required Color activeIconColor,
    required Color inactiveIconColor,
    required bool hasBadge,
    required Color badgeColor,
    required String Function(String) uwuLabelFn,
  }) {
    final navLabel = uwuLabelFn(dest.label);
    final iconColor = isSelected ? activeIconColor : inactiveIconColor;
    return Semantics(
      label: navLabel,
      selected: isSelected,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _selectBottomTab(idx),
        child: SizedBox(
          width: 48.0,
          height: slotHeight,
          child: Center(
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  child: Icon(
                    isSelected ? dest.selectedIcon : dest.icon,
                    key: ValueKey<String>(
                      'rail-${dest.id}-$idx-$isSelected-$isDark',
                    ),
                    size: iconSize,
                    color: iconColor,
                  ),
                ),
                if (hasBadge)
                  Positioned(
                    top: -2,
                    right: -3,
                    child: Container(
                      key: dest == BottomNavDestination.absences
                          ? const ValueKey<String>('bottom-nav-absences-dot')
                          : ValueKey<String>('bottom-nav-${dest.id}-dot'),
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: badgeColor,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isDark ? OledTheme.navSurfaceDark : Colors.white,
                          width: 1.2,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static const List<String> _shortMonthsHu = [
    'Jan.',
    'Febr.',
    'Márc.',
    'Ápr.',
    'Máj.',
    'Jún.',
    'Júl.',
    'Aug.',
    'Szept.',
    'Okt.',
    'Nov.',
    'Dec.',
  ];

  static const List<String> _weekdayNamesHu = [
    '',
    'Hétfő',
    'Kedd',
    'Szerda',
    'Csütörtök',
    'Péntek',
    'Szombat',
    'Vasárnap',
  ];

  String _formatFeedCardDate(DateTime dt) {
    final local = dt.toLocal();
    final month = _shortMonthsHu[(local.month - 1).clamp(0, 11)].toLowerCase();
    return '$month ${local.day}.';
  }

  String _formatDaySectionTitle(DateTime day, DateTime today) {
    final month = _shortMonthsHu[(day.month - 1).clamp(0, 11)];
    final weekday = _weekdayNamesHu[day.weekday.clamp(1, 7)];
    if (day == today.add(const Duration(days: 1))) {
      return 'Holnap • $month ${day.day}.';
    }
    if (day.isAfter(today.add(const Duration(days: 1)))) {
      return '$month ${day.day}. • $weekday';
    }
    if (day == today) return 'Ma';
    if (day == today.subtract(const Duration(days: 1))) return 'Tegnap';
    return '$month ${day.day}.';
  }

  List<({DateTime day, List<HomeActivityItem> items})> _groupFeedItemsByDay(
    List<HomeActivityItem> items,
    DateTime today,
  ) =>
      groupHomeActivityItemsByDay(items, today);

  Widget _buildHomeTransitCard({
    required UserProfilePrefs prefs,
    required CommuteEvaluation? rawEval,
    required bool isLoading,
    required List<Lesson> lessons,
  }) {
    final now = _now();
    final min = MinimalistTokens.of(prefs);
    final eval = MenetrendService.filterVisibleEvaluation(
      evaluation: rawEval,
      todaysLessons: lessons,
      prefs: prefs,
      now: now,
    );
    final activeWindow = (prefs.transitCardEnabled && prefs.transitConfigured)
        ? MenetrendService.commuteWindowForLessons(
            now: now,
            lessons: lessons,
          )
        : null;
    final showLaunchPlaceholder = eval == null &&
        activeWindow != null &&
        (isLoading || !_hasInitialCommuteSynced);

    final Widget slotChild;
    if (eval != null) {
      slotChild = Padding(
        key: const ValueKey<String>('home-transit-ready'),
        padding: EdgeInsets.fromLTRB(
          min.horizontalPagePadding,
          0,
          min.horizontalPagePadding,
          min.enabled ? 8 : 16,
        ),
        child: MenetrendHomeCard(
          evaluation: eval,
          isLoading: isLoading,
          prefs: prefs,
          todaysLessons: lessons,
          now: now,
          onOpenSettings: _openProfileAndSettingsModal,
          onRetry: () => _refreshCommute(),
        ),
      );
    } else if (showLaunchPlaceholder) {
      slotChild = Padding(
        key: const ValueKey<String>('home-transit-loading'),
        padding: EdgeInsets.fromLTRB(
          min.horizontalPagePadding,
          0,
          min.horizontalPagePadding,
          min.enabled ? 8 : 16,
        ),
        child: MenetrendLoadingPlaceholderCard(prefs: prefs),
      );
    } else {
      slotChild = const SizedBox.shrink(
        key: ValueKey<String>('home-transit-hidden'),
      );
    }

    return AnimatedSize(
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeOutCubic,
        layoutBuilder: (currentChild, previousChildren) => Stack(
          alignment: Alignment.topCenter,
          children: [
            for (final prev in previousChildren)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: prev,
              ),
            if (currentChild != null) currentChild,
          ],
        ),
        child: slotChild,
      ),
    );
  }

  Widget _buildSessionExpiredBanner(ThemeData theme, ColorScheme scheme) {
    final accent = OledTheme.semanticForeground(
      const Color(0xFFF59E0B),
      theme.brightness,
    );
    return SoftGlassCard(
      key: const ValueKey<String>('home-session-expired-banner'),
      prefs: _activePrefs,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: OledTheme.semanticBadgeBg(
                    const Color(0xFFF59E0B),
                    theme.brightness,
                  ),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: OledTheme.semanticBadgeBorder(
                      const Color(0xFFF59E0B),
                      theme.brightness,
                    ),
                  ),
                ),
                child: Icon(
                  Icons.lock_clock_rounded,
                  color: accent,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      uwu('A munkamenet lejárt - Újrahitelesítés szükséges'),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      uwu(
                        'A gyorsítótárazott órarended és jegyeid továbbra is megtekinthetők. Jelentkezz be újra a friss adatok szinkronizálásához - minden beállításod megmarad.',
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurface.withValues(alpha: 0.72),
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: RealGlassActionButton(
              prefs: _activePrefs,
              buttonKey: const ValueKey<String>('home-reauth-button'),
              onTap: _isReauthenticating ? null : _handleInPlaceReauthenticate,
              borderRadius: 999,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              tintColor: scheme.primary.withValues(
                alpha: theme.brightness == Brightness.dark ? 0.26 : 0.34,
              ),
              fallback: FilledButton.icon(
                key: const ValueKey<String>('home-reauth-button'),
                onPressed:
                    _isReauthenticating ? null : _handleInPlaceReauthenticate,
                icon: _isReauthenticating
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.login_rounded, size: 17),
                label: Text(
                  uwu(
                    _isReauthenticating
                        ? 'Újrahitelesítés...'
                        : 'Újrahitelesítés (KRÉTA)',
                  ),
                ),
                style: FilledButton.styleFrom(
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_isReauthenticating)
                    const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    Icon(Icons.login_rounded, size: 17, color: scheme.primary),
                  const SizedBox(width: 8),
                  Text(
                    uwu(
                      _isReauthenticating
                          ? 'Újrahitelesítés...'
                          : 'Újrahitelesítés (KRÉTA)',
                    ),
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: scheme.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _selectFeedFilter(
    ActivityFeedFilter filter, {
    bool animatePage = true,
  }) {
    // Sub-tab filtering is a pure in-place list transition (no PageView): the
    // single feed tree stays mounted and each row animates open/closed via
    // `_CollapsibleFeedItem` (240ms easeOutCubic), so matching rows glide up
    // into position without any full-tree rebuild stutter.
    if (_feedFilter != filter) {
      HapticFeedback.selectionClick();
      setState(() => _feedFilter = filter);
    }
  }

  Widget _buildHomeTab(ThemeData theme, ColorScheme scheme) {
    final Widget tabChild;
    if (_isLoading && _data == null) {
      tabChild = HomeSkeletonFeed(
        key: const ValueKey<String>('home-skeleton-feed'),
        prefs: _activePrefs,
      );
    } else {
      final lessons = _data?.todaysLessons ?? const <Lesson>[];
      final allFeedItems = _buildAllFeedItems();
      final today = DateUtils.dateOnly(_now());
      final upcomingExamItems = <HomeActivityItem>[];
      final regularFeedItems = <HomeActivityItem>[];
      for (final item in allFeedItems) {
        if (item.test != null &&
            DateUtils.dateOnly(item.sortDate.toLocal()).isAfter(today)) {
          upcomingExamItems.add(item);
        } else {
          regularFeedItems.add(item);
        }
      }
      upcomingExamItems.sort((a, b) {
        final cmp = a.sortDate.compareTo(b.sortDate);
        if (cmp != 0) return cmp;
        final aLesson = a.test?.lessonNumber ?? 0;
        final bLesson = b.test?.lessonNumber ?? 0;
        return aLesson.compareTo(bLesson);
      });

      final allDayGroups = _groupFeedItemsByDay(regularFeedItems, today);
      final gradeImpacts = SubjectGradeSummary.computeChronologicalGradeImpacts(
        _data?.allGrades ?? const <Grade>[],
      );

      final min = MinimalistTokens.of(_activePrefs);
      final unexcusedOmissions = OmissionsSummary.actionableUnexcused(
        _data?.omissions ?? const <Omission>[],
      );
      final showUnexcusedBanner = _dismissedUnexcusedLoaded &&
          unexcusedOmissions.isNotEmpty &&
          unexcusedOmissions.any(
            (o) => !_dismissedUnexcusedOmissionIds
                .contains(OmissionsSummary.omissionIdentityKey(o)),
          );
      final equipmentItems = _resolveMissingEquipments();
      final recentCutoff = today.subtract(const Duration(days: 30));
      final recentEquipments = equipmentItems
          .where(
            (e) => !DateUtils.dateOnly(e.date.toLocal()).isBefore(recentCutoff),
          )
          .toList();

      Widget buildStackedSummarySection() {
        final scope = AppProvidersScope.maybeOf(context);
        final listenable = Listenable.merge([
          _countdownTick,
          _commuteTick,
          if (!_activePrefs.demoModeEnabled)
            TokenStorageService.reauthRequiredNotifier,
          if (scope != null) scope.commute,
          if (scope != null) scope.theme,
        ]);
        return ListenableBuilder(
          listenable: listenable,
          builder: (context, _) {
            final activePrefs = scope?.settings.prefs ?? _activePrefs;
            final now = _now();
            final stackItems = <HomeSummaryStackItem>[];

            if (!activePrefs.demoModeEnabled &&
                TokenStorageService.reauthRequiredNotifier.value != null) {
              stackItems.add(
                HomeSummaryStackItem(
                  id: 'session-expired',
                  label: 'Munkamenet lejárt',
                  icon: Icons.lock_clock_rounded,
                  card: _buildSessionExpiredBanner(theme, scheme),
                ),
              );
            }
            if (showUnexcusedBanner) {
              stackItems.add(
                HomeSummaryStackItem(
                  id: 'unexcused-omissions',
                  label: 'Igazolatlan hiányzás',
                  icon: Icons.warning_amber_rounded,
                  card: _buildUnexcusedOmissionBanner(
                    theme,
                    scheme,
                    unexcusedOmissions,
                  ),
                ),
              );
            }
            if (_error != null) {
              stackItems.add(
                HomeSummaryStackItem(
                  id: 'home-error',
                  label: 'Hiba',
                  icon: Icons.error_outline_rounded,
                  card: _buildErrorCard(theme, _error!),
                ),
              );
            }

            // Active / Next lesson hero card
            stackItems.add(
              HomeSummaryStackItem(
                id: 'next-lesson',
                label: 'Következő óra',
                icon: Icons.schedule_rounded,
                card: _buildNextLessonHeroCard(theme, scheme, lessons),
              ),
            );

            // MenetrendGO transit card (only when actually visible in commute window)
            final rawEval = scope != null
                ? (scope.commute.evaluation ?? _commuteEval)
                : _commuteEval;
            final isTransitLoading =
                scope != null ? scope.commute.isLoading : _commuteLoading;
            final visibleEval = MenetrendService.filterVisibleEvaluation(
              evaluation: rawEval,
              todaysLessons: lessons,
              prefs: activePrefs,
              now: now,
            );
            final activeWindow = (activePrefs.transitCardEnabled &&
                    activePrefs.transitConfigured)
                ? MenetrendService.commuteWindowForLessons(
                    now: now,
                    lessons: lessons,
                  )
                : null;
            final showLaunchPlaceholder = visibleEval == null &&
                activeWindow != null &&
                (isTransitLoading || !_hasInitialCommuteSynced);

            if (visibleEval != null) {
              stackItems.add(
                HomeSummaryStackItem(
                  id: 'transit',
                  label: 'MenetrendGO',
                  icon: Icons.directions_bus_rounded,
                  card: MenetrendHomeCard(
                    evaluation: visibleEval,
                    isLoading: isTransitLoading,
                    prefs: activePrefs,
                    todaysLessons: lessons,
                    now: now,
                    onOpenSettings: _openProfileAndSettingsModal,
                    onRetry: () => _refreshCommute(),
                  ),
                ),
              );
            } else if (showLaunchPlaceholder) {
              stackItems.add(
                HomeSummaryStackItem(
                  id: 'transit-loading',
                  label: 'MenetrendGO',
                  icon: Icons.directions_bus_rounded,
                  card: MenetrendLoadingPlaceholderCard(prefs: activePrefs),
                ),
              );
            }

            return HomeSummaryCardStack(
              key: const ValueKey<String>('home-summary-card-stack'),
              items: stackItems,
              prefs: activePrefs,
              horizontalPadding: min.horizontalPagePadding,
            );
          },
        );
      }

      final isLandscape = OledTheme.isLandscapeLayout(context);
      if (isLandscape) {
        final headerInfo = _resolveHomeHeaderInfo(_activePrefs);
        final mediaPad = MediaQuery.paddingOf(context);
        final headerRow = Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: _buildGreetingTitleColumn(
                  theme,
                  scheme,
                  _activePrefs,
                  greetingText: headerInfo.greetingText,
                  subtitleText: headerInfo.subtitleText,
                  subtitleMode: headerInfo.subtitleMode,
                  isFunFactMode: headerInfo.isFunFactMode,
                  compactLandscape: true,
                ),
              ),
              const SizedBox(width: 8),
              _buildTopBarStreakBadge(theme, scheme, headerInfo.activeAcctKey),
              ProfileTopBarAvatar(
                prefs: _activePrefs,
                accountKey: headerInfo.activeAcctKey,
                heroTag: '${_activeTabHeroPrefix}_profile_avatar_hero',
                onTap: _openProfileAndSettingsModal,
              ),
            ],
          ),
        );

        final leftPane = Expanded(
          flex: 4,
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(overscroll: false),
            child: SingleChildScrollView(
              key: const PageStorageKey<String>('home-landscape-left-pane'),
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              padding: EdgeInsets.fromLTRB(
                min.enabled ? 6 : 10,
                mediaPad.top + 8,
                min.enabled ? 6 : 8,
                mediaPad.bottom + 14,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  headerRow,
                  if (_activePrefs.devStackedHomeTilesEnabled) ...[
                    buildStackedSummarySection(),
                    const SizedBox(height: 10),
                  ] else ...[
                    if (!_activePrefs.demoModeEnabled)
                      ValueListenableBuilder<String?>(
                        valueListenable:
                            TokenStorageService.reauthRequiredNotifier,
                        builder: (context, reauthReason, _) {
                          return SmoothDynamicReveal(
                            visible: reauthReason != null,
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _buildSessionExpiredBanner(theme, scheme),
                            ),
                          );
                        },
                      ),
                    SmoothDynamicReveal(
                      key: const ValueKey<String>(
                        'home-unexcused-banner-reveal',
                      ),
                      visible: showUnexcusedBanner,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: unexcusedOmissions.isNotEmpty
                            ? _buildUnexcusedOmissionBanner(
                                theme,
                                scheme,
                                unexcusedOmissions,
                              )
                            : const SizedBox.shrink(),
                      ),
                    ),
                    Builder(
                      builder: (context) {
                        final period =
                            TintaWrappedService.activeAutoBannerPeriod(
                          _now(),
                        );
                        final showWrapped = _wrappedBannerLoaded &&
                            !_wrappedBannerDismissed &&
                            period != null;
                        return SmoothDynamicReveal(
                          visible: showWrapped,
                          child: period != null
                              ? Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: TintaWrappedBannerCard(
                                    period: period,
                                    prefs: _activePrefs,
                                    onOpen: () => _openTintaWrapped(period),
                                    onDismiss: () {
                                      setState(
                                        () => _wrappedBannerDismissed = true,
                                      );
                                      unawaited(
                                        TintaWrappedService.dismissBanner(
                                          period: period,
                                          now: _now(),
                                          accountKey: TokenStorageService
                                              .accountKeyForSession(_session),
                                        ),
                                      );
                                    },
                                  ),
                                )
                              : const SizedBox.shrink(),
                        );
                      },
                    ),
                    SmoothDynamicReveal(
                      visible: _error != null,
                      child: _error != null
                          ? Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: _buildErrorCard(theme, _error!),
                            )
                          : const SizedBox.shrink(),
                    ),
                    ValueListenableBuilder<int>(
                      valueListenable: _commuteTick,
                      builder: (context, _, _) {
                        final scope = AppProvidersScope.maybeOf(context);
                        final activePrefs =
                            scope?.settings.prefs ?? widget.prefs;
                        if (scope != null) {
                          return RepaintBoundary(
                            child: ListenableBuilder(
                              listenable: Listenable.merge([
                                scope.commute,
                                scope.theme,
                              ]),
                              builder: (context, _) => _buildHomeTransitCard(
                                prefs: scope.settings.prefs,
                                rawEval:
                                    scope.commute.evaluation ?? _commuteEval,
                                isLoading: scope.commute.isLoading,
                                lessons: lessons,
                              ),
                            ),
                          );
                        }
                        return _buildHomeTransitCard(
                          prefs: activePrefs,
                          rawEval: _commuteEval,
                          isLoading: _commuteLoading,
                          lessons: lessons,
                        );
                      },
                    ),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 240),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      clipBehavior: Clip.hardEdge,
                      child: ValueListenableBuilder<int>(
                        valueListenable: _countdownTick,
                        builder: (context, _, _) =>
                            _buildNextLessonHeroCard(theme, scheme, lessons),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  _buildFilterChipBar(
                    theme,
                    scheme,
                    padding: EdgeInsets.zero,
                  ),
                ],
              ),
            ),
          ),
        );

        final rightPane = Expanded(
          flex: 6,
          child: RepaintBoundary(
            key: const ValueKey<String>('home-landscape-right-pane-boundary'),
            child: TintaPullToRefresh(
              displacement: 64.0,
              edgeOffset: 8.0,
              notificationPredicate: (notification) =>
                  notification.depth == 0 &&
                  notification.metrics.axis == Axis.vertical,
              onRefresh: _handleHomePullToRefresh,
              child: ElasticOverscrollStretchWrapper(
                child: CustomScrollView(
                  key: const PageStorageKey<String>(
                    'home-landscape-right-pane-scroll',
                  ),
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        min.enabled ? 6 : 8,
                        mediaPad.top + 8,
                        min.horizontalPagePadding,
                        mediaPad.bottom + 18,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: HorizontalSubTabSwipeDetector(
                          key: const ValueKey<String>('home-subtab-swipe'),
                          enabled: _activePrefs.horizontalSwipeTarget ==
                              HorizontalSwipeTarget.subTabs,
                          currentIndex: ActivityFeedFilter.values
                              .indexOf(_feedFilter)
                              .clamp(0, ActivityFeedFilter.values.length - 1),
                          itemCount: ActivityFeedFilter.values.length,
                          onIndexChanged: (idx) => _selectFeedFilter(
                            ActivityFeedFilter.values[idx],
                            animatePage: false,
                          ),
                          child: RepaintBoundary(
                            key: const ValueKey<String>(
                              'home-feed-filtered-list',
                            ),
                            child: _buildHomeFeedPageForFilter(
                              theme,
                              scheme,
                              min: min,
                              pageFilter: _feedFilter,
                              today: today,
                              upcomingExamItems: upcomingExamItems,
                              allDayGroups: allDayGroups,
                              recentEquipments: recentEquipments,
                              gradeImpacts: gradeImpacts,
                              isActivePage: true,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 280),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeOutCubic,
          child: Row(
            key: const ValueKey<String>('home-landscape-two-pane'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              leftPane,
              rightPane,
            ],
          ),
        );
      }

      tabChild = CustomScrollView(
        key: const ValueKey<String>('home-loaded-content'),
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: [
          SliverTopAlphaFade(
            fadeListenable: _topScrimOpacityNotifier,
            dissolveHeight: 28.0,
            enabled: isIOSPlatform,
            sliver: SliverPadding(
              padding: EdgeInsets.only(top: min.enabled ? 2 : 6),
              sliver: SliverToBoxAdapter(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_activePrefs.devStackedHomeTilesEnabled) ...[
                      buildStackedSummarySection(),
                      SizedBox(height: min.enabled ? 10 : 14),
                    ] else ...[
                      if (!_activePrefs.demoModeEnabled)
                        ValueListenableBuilder<String?>(
                          valueListenable:
                              TokenStorageService.reauthRequiredNotifier,
                          builder: (context, reauthReason, _) {
                            return SmoothDynamicReveal(
                              visible: reauthReason != null,
                              child: Padding(
                                padding: EdgeInsets.fromLTRB(
                                  min.horizontalPagePadding,
                                  0,
                                  min.horizontalPagePadding,
                                  min.enabled ? 6 : 10,
                                ),
                                child: _buildSessionExpiredBanner(
                                  theme,
                                  scheme,
                                ),
                              ),
                            );
                          },
                        ),
                      SmoothDynamicReveal(
                        key: const ValueKey<String>(
                          'home-unexcused-banner-reveal',
                        ),
                        visible: showUnexcusedBanner,
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            min.horizontalPagePadding,
                            0,
                            min.horizontalPagePadding,
                            min.enabled ? 6 : 10,
                          ),
                          child: unexcusedOmissions.isNotEmpty
                              ? _buildUnexcusedOmissionBanner(
                                  theme,
                                  scheme,
                                  unexcusedOmissions,
                                )
                              : const SizedBox.shrink(),
                        ),
                      ),
                      Builder(
                        builder: (context) {
                          final period =
                              TintaWrappedService.activeAutoBannerPeriod(
                            _now(),
                          );
                          final showWrapped = _wrappedBannerLoaded &&
                              !_wrappedBannerDismissed &&
                              period != null;
                          return SmoothDynamicReveal(
                            visible: showWrapped,
                            child: period != null
                                ? Padding(
                                    padding: EdgeInsets.fromLTRB(
                                      min.horizontalPagePadding,
                                      0,
                                      min.horizontalPagePadding,
                                      min.enabled ? 6 : 10,
                                    ),
                                    child: TintaWrappedBannerCard(
                                      period: period,
                                      prefs: _activePrefs,
                                      onOpen: () => _openTintaWrapped(period),
                                      onDismiss: () {
                                        setState(
                                          () => _wrappedBannerDismissed = true,
                                        );
                                        unawaited(
                                          TintaWrappedService.dismissBanner(
                                            period: period,
                                            now: _now(),
                                            accountKey: TokenStorageService
                                                .accountKeyForSession(_session),
                                          ),
                                        );
                                      },
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          );
                        },
                      ),
                      SmoothDynamicReveal(
                        visible: _error != null,
                        child: _error != null
                            ? Padding(
                                padding: EdgeInsets.fromLTRB(
                                  min.horizontalPagePadding,
                                  0,
                                  min.horizontalPagePadding,
                                  min.enabled ? 6 : 10,
                                ),
                                child: _buildErrorCard(theme, _error!),
                              )
                            : const SizedBox.shrink(),
                      ),
                      ValueListenableBuilder<int>(
                        valueListenable: _commuteTick,
                        builder: (context, _, _) {
                          final scope = AppProvidersScope.maybeOf(context);
                          final activePrefs =
                              scope?.settings.prefs ?? widget.prefs;
                          if (scope != null) {
                            return RepaintBoundary(
                              child: ListenableBuilder(
                                listenable: Listenable.merge([
                                  scope.commute,
                                  scope.theme,
                                ]),
                                builder: (context, _) => _buildHomeTransitCard(
                                  prefs: scope.settings.prefs,
                                  rawEval:
                                      scope.commute.evaluation ?? _commuteEval,
                                  isLoading: scope.commute.isLoading,
                                  lessons: lessons,
                                ),
                              ),
                            );
                          }
                          return _buildHomeTransitCard(
                            prefs: activePrefs,
                            rawEval: _commuteEval,
                            isLoading: _commuteLoading,
                            lessons: lessons,
                          );
                        },
                      ),
                      _maybeHomeEntrance(
                        Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: min.horizontalPagePadding,
                          ),
                          child: AnimatedSize(
                            duration: const Duration(milliseconds: 240),
                            curve: Curves.easeOutCubic,
                            alignment: Alignment.topCenter,
                            clipBehavior: Clip.hardEdge,
                            child: ValueListenableBuilder<int>(
                              valueListenable: _countdownTick,
                              builder: (context, _, _) =>
                                  _buildNextLessonHeroCard(
                                    theme,
                                    scheme,
                                    lessons,
                                  ),
                            ),
                          ),
                        ),
                        1,
                        key: const ValueKey('home-next'),
                      ),
                      SizedBox(height: min.enabled ? 5 : 8),
                    ],
                  ],
                ),
              ),
            ),
          ),
          // Keep the native iOS Liquid Glass UiKitView in its own sliver outside
          // ShaderMaskLayer so Impeller composites the top alpha dissolve onto
          // both the hero card above and feed cards below cleanly.
          SliverPadding(
            padding: EdgeInsets.only(bottom: min.enabled ? 4 : 8),
            sliver: SliverToBoxAdapter(
              child: _maybeHomeEntrance(
                _buildFilterChipBar(theme, scheme),
                2,
                key: const ValueKey('home-chips'),
              ),
            ),
          ),
          SliverTopAlphaFade(
            fadeListenable: _topScrimOpacityNotifier,
            dissolveHeight: 28.0,
            enabled: isIOSPlatform,
            sliver: SliverToBoxAdapter(
              child: HorizontalSubTabSwipeDetector(
                key: const ValueKey<String>('home-subtab-swipe'),
                enabled: _activePrefs.horizontalSwipeTarget ==
                    HorizontalSwipeTarget.subTabs,
                currentIndex: ActivityFeedFilter.values.indexOf(_feedFilter).clamp(
                  0,
                  ActivityFeedFilter.values.length - 1,
                ),
                itemCount: ActivityFeedFilter.values.length,
                onIndexChanged: (idx) => _selectFeedFilter(
                  ActivityFeedFilter.values[idx],
                  animatePage: false,
                ),
                child: RepaintBoundary(
                  key: const ValueKey<String>('home-feed-filtered-list'),
                  child: _buildHomeFeedPageForFilter(
                    theme,
                    scheme,
                    min: min,
                    pageFilter: _feedFilter,
                    today: today,
                    upcomingExamItems: upcomingExamItems,
                    allDayGroups: allDayGroups,
                    recentEquipments: recentEquipments,
                    gradeImpacts: gradeImpacts,
                    isActivePage: true,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    return TintaPullToRefresh(
      displacement: 64.0,
      edgeOffset: 8.0,
      notificationPredicate: (notification) =>
          notification.depth == 0 && notification.metrics.axis == Axis.vertical,
      onRefresh: _handleHomePullToRefresh,
      child: ElasticOverscrollStretchWrapper(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 320),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeOutCubic,
          layoutBuilder: (currentChild, previousChildren) => Stack(
            alignment: Alignment.topCenter,
            children: <Widget>[
              ...previousChildren,
              if (currentChild != null) currentChild,
            ],
          ),
          child: tabChild,
        ),
      ),
    );
  }

  Widget _buildDedicatedHomeworksTab(ThemeData theme, ColorScheme scheme) {
    final min = MinimalistTokens.of(_activePrefs);
    final allFeedItems = _buildAllFeedItems();
    final today = DateUtils.dateOnly(_now());
    final allDayGroups = _groupFeedItemsByDay(allFeedItems, today);
    final gradeImpacts = SubjectGradeSummary.computeChronologicalGradeImpacts(
      _data?.allGrades ?? const <Grade>[],
    );

    return TintaPullToRefresh(
      displacement: 64.0,
      edgeOffset: 8.0,
      onRefresh: _handleHomePullToRefresh,
      child: ElasticOverscrollStretchWrapper(
        child: CustomScrollView(
          key: const PageStorageKey<String>('homeworks-tab-scroll'),
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                min.horizontalPagePadding,
                min.enabled ? 8 : 14,
                min.horizontalPagePadding,
                min.enabled ? 6 : 10,
              ),
              sliver: SliverToBoxAdapter(
                child: Text(
                  uwu('Házi feladatok'),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontSize: min.enabled ? 16 : 19,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: _buildHomeFeedPageForFilter(
                theme,
                scheme,
                min: min,
                pageFilter: ActivityFeedFilter.homeworks,
                today: today,
                upcomingExamItems: const <HomeActivityItem>[],
                allDayGroups: allDayGroups,
                recentEquipments: const <MissingEquipmentItem>[],
                gradeImpacts: gradeImpacts,
                isActivePage: false,
                subtreeKey: const ValueKey<String>('homeworks-tab-feed'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHomeFeedPageForFilter(
    ThemeData theme,
    ColorScheme scheme, {
    required MinimalistTokens min,
    required ActivityFeedFilter pageFilter,
    required DateTime today,
    required List<HomeActivityItem> upcomingExamItems,
    required List<({DateTime day, List<HomeActivityItem> items})> allDayGroups,
    required List<MissingEquipmentItem> recentEquipments,
    required Map<String, GradeImpactDelta> gradeImpacts,
    required bool isActivePage,
    Key? subtreeKey,
  }) {
    bool isFeedItemVisible(HomeActivityItem item) {
      if (!item.matchesFilter(pageFilter)) return false;
      if (pageFilter == ActivityFeedFilter.all && item.homework != null) {
        return !_isHomeworkCompleted(item.homework!);
      }
      return true;
    }

    final daySections = <({
      String sectionId,
      DateTime day,
      int matchingCount,
      int groupIndex,
      bool isVisible,
      double topSpacing,
      String? customTitle,
      bool isUpcomingExamsHeader,
      List<HomeActivityItem> items,
    })>[];
    int visibleGroupOrdinal = 0;
    if (upcomingExamItems.isNotEmpty) {
      final matchingCount = upcomingExamItems.where(isFeedItemVisible).length;
      final groupVisible = matchingCount > 0;
      daySections.add((
        sectionId: 'upcoming-exams',
        day: today.add(const Duration(days: 1)),
        matchingCount: matchingCount,
        groupIndex: 0,
        isVisible: groupVisible,
        topSpacing: 0.0,
        customTitle: 'Közelgő számonkérések',
        isUpcomingExamsHeader: true,
        items: upcomingExamItems,
      ));
      if (groupVisible) {
        visibleGroupOrdinal++;
      }
    }

    for (int gIdx = 0; gIdx < allDayGroups.length; gIdx++) {
      final group = allDayGroups[gIdx];
      final matchingCount = group.items.where(isFeedItemVisible).length;
      final groupVisible = matchingCount > 0;
      final isFirstVisibleGroup = visibleGroupOrdinal == 0;
      final effectiveGroupIdx = upcomingExamItems.isNotEmpty ? gIdx + 1 : gIdx;
      daySections.add((
        sectionId: group.day.toIso8601String(),
        day: group.day,
        matchingCount: matchingCount,
        groupIndex: effectiveGroupIdx,
        isVisible: groupVisible,
        topSpacing: (groupVisible && !isFirstVisibleGroup) ? 14.0 : 0.0,
        customTitle: null,
        isUpcomingExamsHeader: false,
        items: group.items,
      ));
      if (groupVisible) {
        visibleGroupOrdinal++;
      }
    }

    final hasAnyMatching = visibleGroupOrdinal > 0;
    final isDark = theme.brightness == Brightness.dark;
    final innerDividerColor = isDark
        ? OledTheme.borderSubtle.withValues(alpha: 0.90)
        : scheme.outlineVariant.withValues(alpha: 0.48);

    return KeyedSubtree(
      key: subtreeKey ??
          (isActivePage
              ? const ValueKey<String>('home-live-feed')
              : PageStorageKey<String>('home-live-feed-${pageFilter.name}')),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AnimatedSwitcher(
            key: const ValueKey<String>('home-feed-top-extras-switcher'),
            duration: const Duration(milliseconds: 240),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeOutCubic,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SizeTransition(
                sizeFactor: animation,
                axisAlignment: -1.0,
                child: child,
              ),
            ),
            layoutBuilder: (currentChild, previousChildren) => Stack(
              alignment: Alignment.topCenter,
              children: <Widget>[
                ...previousChildren,
                if (currentChild != null) currentChild,
              ],
            ),
            child: pageFilter == ActivityFeedFilter.homeworks &&
                    (_data?.homeworks.isNotEmpty ?? false)
                ? KeyedSubtree(
                    key: const ValueKey<String>('home-mark-all-hw-action'),
                    child: _buildMarkAllHomeworksButton(
                      theme,
                      scheme,
                      (_data?.homeworks ?? const <Homework>[])
                          .where((h) => !_isHomeworkCompleted(h))
                          .toList(),
                    ),
                  )
                : pageFilter == ActivityFeedFilter.all &&
                        recentEquipments.isNotEmpty
                    ? Padding(
                        key: const ValueKey<String>('home-equipment-highlight'),
                        padding: EdgeInsets.fromLTRB(
                          min.horizontalPagePadding,
                          0,
                          min.horizontalPagePadding,
                          min.enabled ? 6 : 10,
                        ),
                        child: _buildMissingEquipmentHighlightCard(
                          theme,
                          scheme,
                          recentEquipments,
                        ),
                      )
                    : const SizedBox.shrink(
                        key: ValueKey<String>('home-feed-top-extras-empty'),
                      ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              min.horizontalPagePadding,
              min.enabled ? 2 : 4,
              min.horizontalPagePadding,
              ((TintaLiquidGlassManager.isRealGlassActive(_activePrefs) ||
                          !min.enabled)
                      ? 108.0
                      : 76.0) +
                  MediaQuery.paddingOf(context).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!hasAnyMatching)
                  _buildEmptyStateCard(
                    theme,
                    scheme,
                    icon: Icons.inbox_rounded,
                    message: uwu(
                      'Nincs megjeleníthető elem ebben a kategóriában.',
                    ),
                  ),
                for (final section in daySections)
                  RepaintBoundary(
                    key: ValueKey<String>('day-boundary-${section.sectionId}'),
                    child: _CollapsibleFeedItem(
                      visible: section.isVisible,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _maybeHomeEntrance(
                            _buildFeedDayHeaderRow(
                              theme,
                              scheme,
                              section.day,
                              section.matchingCount,
                              today,
                              topSpacing: section.topSpacing,
                              customTitle: section.customTitle,
                              isUpcomingExamsHeader:
                                  section.isUpcomingExamsHeader,
                            ),
                            section.groupIndex < 6
                                ? section.groupIndex + 2
                                : 8,
                            key: ValueKey<String>('day-${section.sectionId}'),
                          ),
                          SoftGlassCard(
                            key: ValueKey<String>(
                              'home-day-group-card-${section.sectionId}',
                            ),
                            prefs: _activePrefs,
                            reactiveSnow: true,
                            padding: EdgeInsets.zero,
                            borderRadius: min.enabled
                                ? min.cardRadius
                                : OledTheme.cardRadius,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: () {
                                final rows = <Widget>[];
                                var seenVisibleInGroup = 0;
                                for (int i = 0;
                                    i < section.items.length;
                                    i++) {
                                  final item = section.items[i];
                                  final itemVisible = isFeedItemVisible(item);
                                  final showDividerBefore =
                                      itemVisible && seenVisibleInGroup > 0;
                                  if (itemVisible) {
                                    seenVisibleInGroup++;
                                  }
                                  final tile = _buildActivityFeedTile(
                                    theme,
                                    scheme,
                                    item,
                                    gradeImpacts: gradeImpacts,
                                    grouped: true,
                                  );
                                  rows.add(
                                    _CollapsibleFeedItem(
                                      key: ValueKey<String>(
                                        'feed-boundary-${item.uniqueKey}',
                                      ),
                                      visible: itemVisible,
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          if (showDividerBefore)
                                            Divider(
                                              height: 1,
                                              thickness: 1.0,
                                              indent: min.enabled ? 46 : 54,
                                              endIndent: 14,
                                              color: innerDividerColor,
                                            ),
                                          KeyedSubtree(
                                            key: ValueKey<String>(
                                              'feed-item-${item.uniqueKey}',
                                            ),
                                            child: tile,
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                }
                                return rows;
                              }(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFeedDayHeaderRow(
    ThemeData theme,
    ColorScheme scheme,
    DateTime day,
    int matchingCount,
    DateTime today, {
    double topSpacing = 0,
    String? customTitle,
    bool isUpcomingExamsHeader = false,
  }) {
    final min = MinimalistTokens.of(_activePrefs);
    final effectiveTop = min.enabled && topSpacing > 0 ? 6.0 : topSpacing;
    final titleColor = OledTheme.cardTitleColor(scheme, theme.brightness);
    final mutedMeta = OledTheme.mutedMetadataColor(scheme, theme.brightness);
    if (isUpcomingExamsHeader) {
      return Padding(
        padding: EdgeInsets.fromLTRB(
          4,
          effectiveTop,
          4,
          min.enabled ? 3 : 6,
        ),
        child: Text(
          uwu(customTitle ?? 'Közelgő számonkérések'),
          style: theme.textTheme.titleSmall?.copyWith(
            fontSize: min.enabled ? 12 : 14.5,
            fontWeight: FontWeight.w800,
            color: titleColor,
            letterSpacing: -0.1,
          ),
        ),
      );
    }

    final isUpcomingDay = day.isAfter(today);
    final isTomorrow = day == today.add(const Duration(days: 1));
    final title = customTitle ?? _formatDaySectionTitle(day, today);
    final weekday = _weekdayNamesHu[day.weekday.clamp(1, 7)];
    // For later future days ("Nov. 16. • Hétfő"), weekday is already in title;
    // for tomorrow ("Holnap • Nov. 13.") and today/past, show weekday alongside.
    final showSecondaryWeekday = !isUpcomingDay || isTomorrow;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        4,
        effectiveTop,
        4,
        min.enabled ? 3 : 6,
      ),
      child: Row(
        children: [
          if (isUpcomingDay) ...[
            Icon(
              Icons.upcoming_rounded,
              size: min.enabled ? 13 : 16,
              color: mutedMeta,
            ),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              uwuLabel(title, enabled: _activePrefs.uwuModeEnabled),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                fontSize: min.enabled ? 12 : 15,
                fontWeight: FontWeight.w800,
                color: titleColor,
                letterSpacing: 0.15,
              ),
            ),
          ),
          if (showSecondaryWeekday) ...[
            const SizedBox(width: 8),
            Flexible(
              flex: 0,
              child: Text(
                uwuLabel(weekday, enabled: _activePrefs.uwuModeEnabled),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontSize: min.enabled ? 11 : null,
                  color: mutedMeta,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Builds the restrained, de-AI-ified 'Következő óra' / Live Activity hero
  /// card aligned visually with the refined Home feed cards.
  Widget _buildNextLessonHeroCard(
    ThemeData theme,
    ColorScheme scheme,
    List<Lesson> lessons,
  ) {
    final activePrefs = _activePrefs;
    final status = NextLessonStatus.evaluate(
      lessons,
      _now(),
      prefs: activePrefs,
    );
    final currentOrNext = status.targetLesson;
    final upcoming = status.upcomingLesson;
    final isOngoing = status.phase == NextLessonPhase.ongoing;
    final isBreak = status.phase == NextLessonPhase.betweenLessons;
    final isDark = theme.brightness == Brightness.dark;

    final remainingCount = status.remainingLessonsCount;
    final rightCountText = remainingCount <= 0
        ? ''
        : (remainingCount == 1 ? 'Utolsó óra' : 'Még $remainingCount óra');

    final heroTag =
        currentOrNext != null ? 'home_lesson_num_${currentOrNext.uid}' : null;

    Widget buildHeroPeriodBadge() {
      final lesson = currentOrNext!;
      final accent = scheme.primary;
      final periodLabel =
          lesson.lessonNumber != null ? '${lesson.lessonNumber}.' : '•';
      return BoomerangBadgeHero(
        tag: heroTag,
        child: PeriodCountdownBadge(
          label: periodLabel,
          backgroundColor: accent.withValues(alpha: 0.14),
          border: Border.all(
            color: accent.withValues(alpha: 0.24),
            width: 1.0,
          ),
          textStyle: theme.textTheme.titleMedium!.copyWith(
            color: accent,
            fontWeight: FontWeight.w700,
            height: 1.0,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
          ringColor: accent,
          startTime: isOngoing ? lesson.start.toLocal() : null,
          endTime: isOngoing ? lesson.end.toLocal() : null,
          clock: widget.clock,
          remainingFraction: null,
          outerSize: 54,
          innerSize: 40,
          idleSize: 44,
          idleShape: BoxShape.circle,
          strokeWidth: 3.5,
        ),
      );
    }

    final rawCurrentSubj = currentOrNext != null
        ? (currentOrNext.subject?.name ?? currentOrNext.name)
        : '';
    final currentSubjTitle = currentOrNext != null
        ? activePrefs.resolveSubjectName(
            rawCurrentSubj,
            currentOrNext.subject?.uid,
          )
        : '';

    final String timeAndRoomMeta;
    final String teacherMeta;
    final bool isSubTeacher;
    if (currentOrNext != null) {
      final timeRangeStr =
          '${_timeFormat.format(currentOrNext.start.toLocal())} - ${_timeFormat.format(currentOrNext.end.toLocal())}';
      final cleanRoom = sanitizeKretaString(currentOrNext.roomName);
      timeAndRoomMeta =
          cleanRoom.isNotEmpty ? '$timeRangeStr • $cleanRoom' : timeRangeStr;

      final subName = validSubstituteTeacherForLesson(currentOrNext) ?? '';
      isSubTeacher = subName.isNotEmpty;
      final rawTeacher = isSubTeacher
          ? subName
          : sanitizeKretaString(currentOrNext.teacher);
      teacherMeta = rawTeacher.isEmpty
          ? ''
          : (isSubTeacher
              ? 'Helyettes: ${activePrefs.resolveTeacherName(rawTeacher)}'
              : activePrefs.resolveTeacherName(rawTeacher));
    } else {
      timeAndRoomMeta = '';
      teacherMeta = '';
      isSubTeacher = false;
    }

    final min = MinimalistTokens.of(activePrefs);
    void openLessonPopup(
      Lesson target, {
      required String tag,
      BuildContext? tapContext,
    }) {
      showLessonInspectionModal(
        context,
        target,
        heroTag: tag,
        sourceRect: tapContext != null ? captureSourceRect(tapContext) : null,
        prefs: activePrefs,
        homework: KretaClient.findHomeworkForLesson(
          target,
          _data?.homeworks ?? const <Homework>[],
        ),
        tests: KretaClient.findTestsForLesson(
          target,
          _data?.tests ?? const <Test>[],
        ),
      );
    }

    final splitOngoingTapTargets =
        isOngoing && currentOrNext != null && upcoming != null;

    final localNow = _now().toLocal();
    final isWeekend = localNow.weekday == DateTime.saturday ||
        localNow.weekday == DateTime.sunday;
    final todaysCount = lessons
        .where((l) => DateUtils.dateOnly(l.start.toLocal()) == DateUtils.dateOnly(_now().toLocal()))
        .length;
    final scheduleForToday = _schoolYearSchedule ??
        SchoolYearScheduleService.buildNationalHungarianSchedule(
          SchoolYearScheduleService.resolveSchoolYearStart(localNow),
        );
    final devPreviewMode = activePrefs.devHomeCardPreviewMode;
    final hasPreviewOverride =
        devPreviewMode == 'winter_break' ||
        devPreviewMode == 'christmas' ||
        devPreviewMode == 'new_year';
    final allowSeasonalCardReplacement =
        hasPreviewOverride || todaysCount == 0;

    FestiveHolidayInfo? festiveHoliday;
    ActiveSchoolBreakInfo? activeBreak;
    if (allowSeasonalCardReplacement) {
      if (devPreviewMode == 'christmas') {
        festiveHoliday = SchoolYearScheduleService.resolveFestiveHolidayOn(
          DateTime(localNow.year, DateTime.december, 25),
          schedule: scheduleForToday,
        );
        activeBreak = SchoolYearScheduleService.resolveActiveBreakOn(
          scheduleForToday,
          DateTime(localNow.year, DateTime.december, 25),
        );
      } else if (devPreviewMode == 'new_year') {
        festiveHoliday = SchoolYearScheduleService.resolveFestiveHolidayOn(
          DateTime(localNow.year, DateTime.january, 1),
          schedule: scheduleForToday,
        );
      } else if (devPreviewMode == 'winter_break') {
        final winterDate = DateTime(
          SchoolYearScheduleService.resolveSchoolYearStart(localNow),
          DateTime.december,
          28,
        );
        activeBreak = SchoolYearScheduleService.resolveActiveBreakOn(
              scheduleForToday,
              winterDate,
            ) ??
            ActiveSchoolBreakInfo(
              event: SchoolYearEvent(
                id: 'preview_winter_break',
                title: 'Téli szünet',
                startDate: DateTime(localNow.year, 12, 20),
                endDate: DateTime(localNow.year + 1, 1, 3),
                type: SchoolYearEventType.schoolBreak,
              ),
              breakName: 'Téli szünet',
              daysRemaining: 6,
              nextSchoolDay: DateTime(localNow.year + 1, 1, 4),
            );
      } else {
        festiveHoliday = SchoolYearScheduleService.resolveFestiveHolidayOn(
          localNow,
          schedule: scheduleForToday,
        );
        activeBreak = SchoolYearScheduleService.resolveActiveBreakOn(
          scheduleForToday,
          localNow,
          referenceDate: localNow,
        );
      }
    }

    if (festiveHoliday != null || activeBreak != null) {
      final isHoliday = festiveHoliday != null;
      final accentCol = isHoliday
          ? festiveHoliday.accentColor
          : const Color(0xFF10B981);
      final badgeText = isHoliday
          ? festiveHoliday.badgeLabel
          : activeBreak!.breakName.toUpperCase();
      final cardTitle = isHoliday
          ? festiveHoliday.title
          : 'Kellemes szünetet!';
      final nextSchoolLabel = activeBreak != null
          ? SchoolYearScheduleService.formatHungarianDateWithWeekday(
              activeBreak.nextSchoolDay,
            )
          : null;
      final cardSubtitle = isHoliday
          ? festiveHoliday.subtitle
          : 'Még ${activeBreak!.daysRemaining} nap van hátra a szünetből • Következő tanítási nap: $nextSchoolLabel';

      final seasonalCard = ChristmasSnowCap(
        enabled: activePrefs.christmasModeEnabled,
        borderRadius: min.cardRadius,
        child: SoftGlassCard(
          key: ValueKey<String>(
            isHoliday ? 'home-holiday-card' : 'home-break-card',
          ),
          prefs: activePrefs,
          padding: min.enabled
              ? const EdgeInsets.symmetric(horizontal: 10, vertical: 8)
              : const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
          borderRadius: min.cardRadius,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    uwu(badgeText, enabled: activePrefs.uwuModeEnabled),
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: min.enabled ? 9.5 : 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: OledTheme.semanticForeground(
                        accentCol,
                        theme.brightness,
                      ),
                    ),
                  ),
                  if (hasPreviewOverride) ...[
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: accentCol.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'ELŐNÉZET',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: OledTheme.semanticForeground(
                            accentCol,
                            theme.brightness,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              SizedBox(height: min.enabled ? 5 : 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: accentCol.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: accentCol.withValues(alpha: 0.30),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      isHoliday
                          ? festiveHoliday.icon
                          : Icons.beach_access_rounded,
                      color: OledTheme.semanticForeground(
                        accentCol,
                        theme.brightness,
                      ),
                      size: 21,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          uwu(cardTitle, enabled: activePrefs.uwuModeEnabled),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w900,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          uwu(
                            cardSubtitle,
                            enabled: activePrefs.uwuModeEnabled,
                          ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurface.withValues(alpha: 0.72),
                            height: 1.32,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        if (isHoliday && activeBreak != null) ...[
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: accentCol.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              uwu(
                                '${activeBreak.breakName} • Még ${activeBreak.daysRemaining} nap hátra',
                                enabled: activePrefs.uwuModeEnabled,
                              ),
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: OledTheme.semanticForeground(
                                  accentCol,
                                  theme.brightness,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );

      return TactileBounce(
        pressedScale: 0.97,
        onTap: () => _openSchoolYearScheduleScreen(activePrefs),
        child: seasonalCard,
      );
    }

    final showWeekendState = isWeekend &&
        (todaysCount == 0 ||
            status.phase == NextLessonPhase.completedForToday ||
            currentOrNext == null);
    final activeAcctKey = TokenStorageService.accountKeyForSession(_session);
    final weekendName = GreetingUtils.resolveDisplayName(
      customNickname: activePrefs.demoModeEnabled
          ? activePrefs.nickname
          : activePrefs.nicknameForAccount(activeAcctKey),
      fullStudentName: _data?.student?.name,
      defaultFirstName: '',
    ).trim();
    final daysUntilMonday = (DateTime.monday - localNow.weekday + 7) % 7;
    final effectiveDaysUntilMonday =
        daysUntilMonday == 0 ? 7 : daysUntilMonday;
    final nextMonday =
        DateUtils.dateOnly(localNow).add(Duration(days: effectiveDaysUntilMonday));
    final nextSunday = nextMonday.add(const Duration(days: 6));
    final nextWeekExamsCount = (_data?.tests ?? const <Test>[]).where((t) {
      final day = DateUtils.dateOnly(t.date.toLocal());
      return !day.isBefore(nextMonday) && !day.isAfter(nextSunday);
    }).length;
    final nextWeekHomeworkCount =
        (_data?.homeworks ?? const <Homework>[]).where((hw) {
      if (_isHomeworkCompleted(hw)) return false;
      final day = DateUtils.dateOnly(hw.dueDate.toLocal());
      return !day.isBefore(nextMonday) && !day.isAfter(nextSunday);
    }).length;

    Widget buildCurrentLessonHeaderAndBody() {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showWeekendState) ...[
            Text(
              uwu('HÉTVÉGE VAN').toUpperCase(),
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: min.enabled ? 9.5 : 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
                color: scheme.primary.withValues(alpha: 0.88),
              ),
            ),
            SizedBox(height: min.enabled ? 5 : 8),
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.weekend_rounded,
                    color: scheme.primary,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        uwu(
                          weekendName.isNotEmpty
                              ? 'Jó hétvégét, $weekendName!'
                              : 'Jó hétvégét!',
                        ),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        uwu(
                          'Jövő héten $nextWeekExamsCount számonkérés és $nextWeekHomeworkCount házi vár rád',
                          enabled: activePrefs.uwuModeEnabled,
                        ),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurface.withValues(alpha: 0.68),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ] else ...[
            if (status.phase != NextLessonPhase.completedForToday) ...[
              Row(
                children: [
                  Text(
                    uwu(
                      isOngoing
                          ? 'FOLYAMATBAN'
                          : isBreak
                              ? 'SZÜNET'
                              : 'KÖVETKEZŐ ÓRA',
                    ).toUpperCase(),
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: min.enabled ? 9.5 : 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.8,
                      color: (isOngoing || isBreak)
                          ? scheme.primary.withValues(alpha: 0.85)
                          : scheme.onSurface.withValues(alpha: 0.50),
                    ),
                  ),
                  const Spacer(),
                  if (isOngoing && currentOrNext != null)
                    LiveCountdownProgressScope(
                      startTime: currentOrNext.start.toLocal(),
                      endTime: currentOrNext.end.toLocal(),
                      clock: widget.clock,
                      builder: (_, snap) => Text(
                        uwu(snap.formattedCompactRemaining(suffix: ' hátra')),
                        maxLines: 1,
                        softWrap: false,
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontSize: min.enabled ? 10.5 : 12,
                          color: scheme.onSurface.withValues(alpha: 0.56),
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    )
                  else
                    Text(
                      uwu(rightCountText),
                      maxLines: 1,
                      softWrap: false,
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontSize: min.enabled ? 10.5 : 12,
                        color: scheme.onSurface.withValues(alpha: 0.56),
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
              SizedBox(height: min.enabled ? 5 : 8),
            ],
            if (status.phase == NextLessonPhase.completedForToday ||
                currentOrNext == null)
              Row(
                children: [
                  Icon(
                    Icons.celebration_rounded,
                    color: scheme.primary,
                    size: 26,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          uwu('Ma már nincs több órád!'),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          uwu(
                            status.totalLessonsCount > 0
                                ? 'Mind a(z) ${status.totalLessonsCount} mai tanóra lezajlott. Koppints a teljes órarendért!'
                                : 'Mára nincs rögzített tanóra. Koppints a heti órarend megnyitásához!',
                            enabled: activePrefs.uwuModeEnabled,
                          ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurface.withValues(alpha: 0.62),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              )
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  buildHeroPeriodBadge(),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          uwuLabel(
                            currentSubjTitle,
                            enabled: activePrefs.uwuModeEnabled,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                            height: 1.18,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          uwuLabel(
                            timeAndRoomMeta,
                            enabled: activePrefs.uwuModeEnabled,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface.withValues(alpha: 0.76),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        if (teacherMeta.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            uwuLabel(
                              teacherMeta,
                              enabled: activePrefs.uwuModeEnabled,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 12.5,
                              fontWeight: isSubTeacher
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: isSubTeacher
                                  ? OledTheme.semanticForeground(
                                      const Color(0xFFF59E0B),
                                      theme.brightness,
                                    )
                                  : scheme.onSurface.withValues(alpha: 0.56),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
          ],
        ],
      );
    }

    final heroCard = ChristmasSnowCap(
      enabled: activePrefs.christmasModeEnabled,
      borderRadius: min.cardRadius,
      child: SoftGlassCard(
        prefs: activePrefs,
        padding: min.enabled
            ? const EdgeInsets.symmetric(horizontal: 10, vertical: 8)
            : const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
        borderRadius: min.cardRadius,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (splitOngoingTapTargets && !showWeekendState)
              Builder(
                builder: (tapCtx) => TactileBounce(
                  key: const ValueKey<String>('home-current-lesson-tap-target'),
                  pressedScale: 0.98,
                  onTap: () => openLessonPopup(
                    currentOrNext,
                    tag: heroTag ?? '',
                    tapContext: tapCtx,
                  ),
                  child: buildCurrentLessonHeaderAndBody(),
                ),
              )
            else
              buildCurrentLessonHeaderAndBody(),
            if (!showWeekendState && currentOrNext != null && isOngoing) ...[
              const SizedBox(height: 14),
              Divider(
                color: theme.dividerColor.withValues(alpha: 0.65),
                height: 1,
              ),
              const SizedBox(height: 12),
              if (upcoming != null)
                Builder(
                  builder: (tapCtx) => TactileBounce(
                    key: const ValueKey<String>('home-next-lesson-tap-target'),
                    pressedScale: 0.98,
                    onTap: () => openLessonPopup(
                      upcoming,
                      tag: 'home_lesson_upcoming_${upcoming.uid}',
                      tapContext: tapCtx,
                    ),
                    child: _buildUpcomingNextLessonRow(theme, scheme, upcoming),
                  ),
                )
              else
                _buildUpcomingNextLessonRow(theme, scheme, upcoming),
            ] else if (!showWeekendState &&
                currentOrNext != null &&
                (status.phase == NextLessonPhase.beforeFirstFarAway ||
                    status.phase ==
                        NextLessonPhase.beforeFirstWithinTwoHours)) ...[
              const SizedBox(height: 12),
              _PreClassCountdownBanner(
                targetStartLocal: currentOrNext.start.toLocal(),
                textTransform: (s) => uwuLabel(
                  s,
                  enabled: activePrefs.uwuModeEnabled,
                ),
                clock: widget.clock,
                onReachedStart: () {
                  if (mounted) _countdownTick.value++;
                },
              ),
            ] else if (!showWeekendState &&
                currentOrNext != null &&
                isBreak &&
                status.previousLesson != null) ...[
              const SizedBox(height: 12),
              LiveCountdownProgressScope(
                startTime: status.previousLesson!.end.toLocal(),
                    endTime: currentOrNext.start.toLocal(),
                    clock: widget.clock,
                    builder: (_, snap) {
                      final totalMs = currentOrNext.start
                          .difference(status.previousLesson!.end)
                          .inMilliseconds
                          .clamp(1, 86400000);
                      final elapsedMs = _now()
                          .difference(status.previousLesson!.end.toLocal())
                          .inMilliseconds
                          .clamp(0, totalMs);
                      final elapsed = (elapsedMs / totalMs).clamp(0.03, 1.0);
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            uwu(
                              'Kezdés: ${snap.formattedCompactRemaining(suffix: ' múlva')}',
                              enabled: activePrefs.uwuModeEnabled,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: scheme.primary,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(
                              key: const ValueKey<String>(
                                'home-break-countdown-progress',
                              ),
                              value: elapsed,
                              minHeight: 7.5,
                              backgroundColor: scheme.onSurface.withValues(
                                alpha: isDark ? 0.12 : 0.10,
                              ),
                              valueColor: AlwaysStoppedAnimation<Color>(
                                scheme.primary,
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ] else if (!showWeekendState &&
                    currentOrNext != null &&
                    status.phase != NextLessonPhase.completedForToday) ...[
                  const SizedBox(height: 10),
                  Text(
                    uwuLabel(
                      status.countdownLabel,
                      enabled: activePrefs.uwuModeEnabled,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
          ],
        ),
      ),
    );

    if (splitOngoingTapTargets && !showWeekendState) {
      return heroCard;
    }
    return Builder(
      builder: (tapCtx) => TactileBounce(
        pressedScale: 0.97,
        onTap: (!showWeekendState && currentOrNext != null)
            ? () => openLessonPopup(
                  currentOrNext,
                  tag: heroTag ?? '',
                  tapContext: tapCtx,
                )
            : () {
                if (!_selectDestination(BottomNavDestination.timetable)) {
                  if (!_selectDestination(BottomNavDestination.homeworks)) {
                    _selectFeedFilter(ActivityFeedFilter.homeworks);
                  }
                }
              },
        child: heroCard,
      ),
    );
  }

  Widget _buildUpcomingNextLessonRow(
    ThemeData theme,
    ColorScheme scheme,
    Lesson? upcoming,
  ) {
    if (upcoming == null) {
      return Text(
        uwu('Utolsó óra ma • Utána vége a tanításnak!'),
        style: theme.textTheme.labelMedium?.copyWith(
          color: scheme.onSurface.withValues(alpha: 0.65),
          fontWeight: FontWeight.w600,
        ),
      );
    }

    final rawNext = upcoming.subject?.name ?? upcoming.name;
    final nextSubj = _activePrefs.resolveSubjectName(
      rawNext,
      upcoming.subject?.uid,
    );
    final periodLabel =
        upcoming.lessonNumber != null ? '${upcoming.lessonNumber}.' : '•';

    final upcomingHeroTag = 'home_lesson_upcoming_${upcoming.uid}';
    return Row(
      children: [
        BoomerangBadgeHero(
          tag: upcomingHeroTag,
          child: Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.14),
              shape: BoxShape.circle,
              border: Border.all(
                color: scheme.primary.withValues(alpha: 0.24),
                width: 1.0,
              ),
            ),
            child: Center(
              child: Padding(
                padding: EdgeInsets.only(
                  left: periodLabel.endsWith('.') ? 1.5 : 0.0,
                ),
                child: Text(
                  periodLabel,
                  textAlign: TextAlign.center,
                  textHeightBehavior: const TextHeightBehavior(
                    applyHeightToFirstAscent: false,
                    applyHeightToLastDescent: false,
                  ),
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    height: 1.0,
                    color: scheme.primary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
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
                  'Következő: $nextSubj',
                  enabled: _activePrefs.uwuModeEnabled,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                ),
              ),
              Text(
                uwuLabel(
                  '${_timeFormat.format(upcoming.start.toLocal())} - ${_timeFormat.format(upcoming.end.toLocal())}'
                  '${upcoming.roomName != null && upcoming.roomName!.trim().isNotEmpty ? ' • ${upcoming.roomName!.trim()}' : ''}',
                  enabled: _activePrefs.uwuModeEnabled,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurface.withValues(alpha: 0.62),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        Icon(
          Icons.chevron_right_rounded,
          size: 18,
          color: scheme.onSurface.withValues(alpha: 0.42),
        ),
      ],
    );
  }

  Widget _buildMarkAllHomeworksButton(
    ThemeData theme,
    ColorScheme scheme,
    List<Homework> pendingHomeworks,
  ) {
    final hwColor = OledTheme.semanticForeground(
      const Color(0xFF00BFA5),
      theme.brightness,
    );
    const hwBase = Color(0xFF00BFA5);
    final hasPending = pendingHomeworks.isNotEmpty;
    final foreground =
        hasPending ? hwColor : scheme.onSurface.withValues(alpha: 0.45);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Align(
        alignment: Alignment.centerRight,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: hasPending
                ? () => _markAllPendingHomeworksCompleted(pendingHomeworks)
                : null,
            borderRadius: BorderRadius.circular(12),
            child: Ink(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: hasPending
                    ? hwBase.withValues(alpha: 0.12)
                    : scheme.surfaceContainerHigh.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: hasPending
                      ? hwColor.withValues(alpha: 0.32)
                      : scheme.outlineVariant.withValues(alpha: 0.2),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.done_all_rounded,
                    size: 16,
                    color: foreground,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      uwu('Összes házi megjelölése készként'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: foreground,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFilterChipBar(
    ThemeData theme,
    ColorScheme scheme, {
    EdgeInsetsGeometry? padding,
  }) {
    final selectedIndex = ActivityFeedFilter.values.indexOf(_feedFilter);
    final min = MinimalistTokens.of(_activePrefs);
    final isRealGlass = TintaLiquidGlassManager.isRealGlassActive(_activePrefs);
    final hideIcons = isRealGlass || isIOSPlatform;
    final barHeight = isIOSPlatform ? 44.0 : min.tabBarHeight;
    return SizedBox(
      width: double.infinity,
      height: barHeight,
      child: LiquidBubbleTabBar(
        height: barHeight,
        fontSize: isIOSPlatform
            ? 13.0
            : (isRealGlass ? (min.enabled ? 11.0 : 11.5) : min.tabFontSize),
        padding: padding ??
            EdgeInsets.symmetric(
              horizontal: min.horizontalPagePadding,
            ),
        itemPadding: isIOSPlatform
            ? const EdgeInsets.symmetric(horizontal: 5, vertical: 6.0)
            : (min.enabled
                ? const EdgeInsets.symmetric(horizontal: 4, vertical: 3)
                : const EdgeInsets.symmetric(horizontal: 5, vertical: 5)),
        equalFlex: isIOSPlatform,
        liquidGlassEnabled: _activePrefs.liquidGlassEnabled,
        realGlassStyle: RealGlassBarStyle.borderlessLens,
        realGlassSegmentHorizontalPadding: 5.0,
        selectedIndex: selectedIndex < 0 ? 0 : selectedIndex,
        items: [
          for (final filter in ActivityFeedFilter.values)
            LiquidBubbleTabItem(
              label: uwu(
                (isIOSPlatform && filter == ActivityFeedFilter.tests)
                    ? 'Számonk.'
                    : filter.label,
              ),
              icon: hideIcons ? null : filter.icon,
            ),
        ],
        onSelected: (idx) => _selectFeedFilter(ActivityFeedFilter.values[idx]),
      ),
    );
  }

  List<MissingEquipmentItem> _resolveMissingEquipments() {
    final stored = _data?.missingEquipments ?? const <MissingEquipmentItem>[];
    final derived = MissingEquipmentItem.extractMissingEquipments(
      grades: _data?.allGrades ?? const <Grade>[],
      omissions: _data?.omissions ?? const <Omission>[],
      messages: _data?.messages ?? const <KretaMessage>[],
    );
    return MissingEquipmentItem.deduplicateAndSort([...stored, ...derived]);
  }

  List<HomeActivityItem> _buildAllFeedItems() {
    final grades = (_data?.allGrades ?? const <Grade>[])
        .where((g) => !MissingEquipmentItem.isMissingEquipmentGrade(g));
    final homeworks = _data?.homeworks ?? const <Homework>[];
    final tests = _data?.tests ?? const <Test>[];
    final equipments = _resolveMissingEquipments();

    return <HomeActivityItem>[
      ...grades.map(HomeActivityItem.grade),
      ...homeworks.map(HomeActivityItem.homework),
      ...tests.map(HomeActivityItem.test),
      ...equipments.map(HomeActivityItem.missingEquipment),
    ];
  }

  Widget _buildActivityFeedTile(
    ThemeData theme,
    ColorScheme scheme,
    HomeActivityItem item, {
    Map<String, GradeImpactDelta> gradeImpacts = const {},
    bool grouped = false,
  }) {
    if (item.grade != null) {
      final g = item.grade!;
      return _buildGradeFeedCard(
        theme,
        scheme,
        g,
        impactDelta: gradeImpacts[SubjectGradeSummary.gradeImpactKey(g)],
        grouped: grouped,
      );
    }
    if (item.homework != null) {
      return _buildHomeworkFeedCard(
        theme,
        scheme,
        item.homework!,
        grouped: grouped,
      );
    }
    if (item.missingEquipment != null) {
      return _buildMissingEquipmentFeedCard(
        theme,
        scheme,
        item.missingEquipment!,
        grouped: grouped,
      );
    }
    return _buildTestFeedCard(theme, scheme, item.test!, grouped: grouped);
  }

  Widget _buildUnexcusedOmissionBanner(
    ThemeData theme,
    ColorScheme scheme,
    List<Omission> unexcusedOmissions,
  ) {
    final min = MinimalistTokens.of(_activePrefs);
    final hasPending = unexcusedOmissions.any(OmissionsSummary.isPendingExcuse);
    final accent = hasPending
        ? OledTheme.omissionPendingOrangeColor(theme.brightness)
        : OledTheme.omissionUnexcusedRedColor(theme.brightness);
    final absenceCount =
        unexcusedOmissions.where((o) => !OmissionsSummary.isTardiness(o)).length;
    final lateCount = unexcusedOmissions.length - absenceCount;

    final String headline;
    if (absenceCount > 0 && lateCount > 0) {
      headline = hasPending
          ? '$absenceCount hiányzás és $lateCount késés igazolásra vár'
          : '$absenceCount igazolatlan hiányzás és $lateCount késés';
    } else if (lateCount > 0) {
      headline = hasPending
          ? '$lateCount igazolandó késés'
          : '$lateCount igazolatlan késés';
    } else {
      headline = hasPending
          ? '$absenceCount igazolandó hiányzás'
          : '$absenceCount igazolatlan hiányzás';
    }

    final latest = unexcusedOmissions.first;
    final subj = _activePrefs.resolveSubjectName(
      latest.subject.name,
      latest.subject.uid,
    );
    final dayStr = _formatFeedCardDate(latest.date);
    final classNoStr = latest.lesson?.classNo != null
        ? ' •\u00A0${latest.lesson!.classNo}.\u00A0óra'
        : '';
    final extraCount = unexcusedOmissions.length - 1;
    final detailLine = extraCount > 0
        ? '$subj • $dayStr$classNoStr (+$extraCount további)'
        : '$subj • $dayStr$classNoStr';

    return TactileBounce(
      pressedScale: 0.985,
      onTap: () => _selectDestination(BottomNavDestination.absences),
      child: SoftGlassCard(
        key: const ValueKey<String>('home-unexcused-banner'),
        prefs: _activePrefs,
        padding: min.enabled
            ? const EdgeInsets.fromLTRB(10, 8, 6, 8)
            : const EdgeInsets.fromLTRB(14, 12, 8, 12),
        borderRadius: min.enabled ? min.cardRadius : OledTheme.largeRadius,
        border: Border.all(
          color: accent.withValues(alpha: 0.56),
          width: min.enabled ? 1.0 : 1.3,
        ),
        child: Row(
          children: [
            Container(
              width: min.enabled ? 28 : 30,
              height: min.enabled ? 28 : 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.warning_amber_rounded,
                color: accent,
                size: min.enabled ? 15 : 17,
              ),
            ),
            SizedBox(width: min.enabled ? 8 : 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    uwuLabel(headline, enabled: _activePrefs.uwuModeEnabled),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: (min.enabled
                            ? theme.textTheme.labelMedium
                            : theme.textTheme.titleSmall)
                        ?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: accent,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    uwuLabel(detailLine, enabled: _activePrefs.uwuModeEnabled),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: min.enabled ? 10.5 : 12,
                      color: scheme.onSurface.withValues(alpha: 0.72),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (_activePrefs.devMommyModeEnabled) ...[
                    const SizedBox(height: 3),
                    Text(
                      MommyHelper.absenceReaction(
                        unexcusedOmissions.length,
                        tierOverride: _activePrefs.devMommyModeTier,
                      ),
                      softWrap: true,
                      maxLines: 4,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: min.enabled ? 11.5 : 12.0,
                        height: 1.28,
                        color: const Color(0xFFF43F5E),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            IconButton(
              key: const ValueKey<String>('home-unexcused-banner-dismiss'),
              tooltip: 'Elrejtés',
              visualDensity: VisualDensity.compact,
              onPressed: () => _dismissUnexcusedBanner(unexcusedOmissions),
              icon: Icon(
                Icons.close_rounded,
                size: min.enabled ? 16 : 18,
                color: scheme.onSurface.withValues(alpha: 0.58),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMissingEquipmentHighlightCard(
    ThemeData theme,
    ColorScheme scheme,
    List<MissingEquipmentItem> recentItems,
  ) {
    final min = MinimalistTokens.of(_activePrefs);
    final badgeBg = OledTheme.neutralBadgeSurface(scheme, theme.brightness);
    final badgeGlyph = OledTheme.neutralBadgeGlyph(scheme, theme.brightness);
    final titleColor = OledTheme.cardTitleColor(scheme, theme.brightness);
    final subtitleColor = OledTheme.cardSubtitleColor(scheme, theme.brightness);
    final mutedMeta = OledTheme.mutedMetadataColor(scheme, theme.brightness);
    final latest = recentItems.first;
    final dayStr = _formatFeedCardDate(latest.date);
    final noteClean = latest.note.trim();
    final teacherClean = _activePrefs.resolveTeacherName(latest.teacher).trim();
    final detailParts = <String>[
      latest.subjectName,
      dayStr,
      if (teacherClean.isNotEmpty) teacherClean,
    ];

    return Builder(
      builder: (cardCtx) => TactileBounce(
        pressedScale: 0.985,
        onTap: () => _openMissingEquipmentModal(
          latest,
          sourceRect: captureSourceRect(cardCtx),
        ),
        child: SoftGlassCard(
        key: const ValueKey<String>('home-missing-equipment-card'),
        prefs: _activePrefs,
        padding: min.tilePadding,
        borderRadius: min.cardRadius,
        child: Row(
          children: [
            Container(
              width: min.enabled ? 28 : 30,
              height: min.enabled ? 28 : 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: badgeBg,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.backpack_outlined,
                color: badgeGlyph,
                size: min.enabled ? 15 : 16,
              ),
            ),
            SizedBox(width: min.enabled ? 9 : 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Text(
                        uwuLabel(
                          recentItems.length > 1
                              ? 'Felszereléshiány (${recentItems.length})'
                              : 'Felszereléshiány',
                          enabled: _activePrefs.uwuModeEnabled,
                        ),
                        style: TextStyle(
                          fontSize: min.enabled ? 12 : 13,
                          fontWeight: FontWeight.w700,
                          color: titleColor,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          uwuLabel(
                            detailParts.join(' • '),
                            enabled: _activePrefs.uwuModeEnabled,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: min.enabled ? 10.5 : 11.5,
                            color: mutedMeta,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (noteClean.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      uwuLabel(noteClean, enabled: _activePrefs.uwuModeEnabled),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: min.enabled ? 10.5 : 12,
                        color: subtitleColor,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: min.enabled ? 15 : 18,
              color: mutedMeta,
            ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _buildMissingEquipmentFeedCard(
    ThemeData theme,
    ColorScheme scheme,
    MissingEquipmentItem item, {
    bool grouped = false,
  }) {
    final min = MinimalistTokens.of(_activePrefs);
    final badgeBg = OledTheme.neutralBadgeSurface(scheme, theme.brightness);
    final badgeGlyph = OledTheme.neutralBadgeGlyph(scheme, theme.brightness);
    final titleColor = OledTheme.cardTitleColor(scheme, theme.brightness);
    final mutedMeta = OledTheme.mutedMetadataColor(scheme, theme.brightness);
    final dayStr = _formatFeedCardDate(item.date);
    final teacherClean = _activePrefs.resolveTeacherName(item.teacher).trim();
    final noteClean = item.note.trim();
    final primary = noteClean.isNotEmpty ? noteClean : item.title;
    final subParts = <String>[
      item.subjectName,
      if (teacherClean.isNotEmpty) teacherClean,
    ];

    final equipIconSize = min.enabled ? 28.0 : 40.0;
    final equipBorderColor = theme.brightness == Brightness.dark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.08);
    final rowContent = Row(
      children: [
        Container(
          width: equipIconSize,
          height: equipIconSize,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: badgeBg,
            shape: BoxShape.circle,
            border: Border.all(color: equipBorderColor, width: 1.0),
          ),
          child: Icon(
            Icons.backpack_outlined,
            color: badgeGlyph,
            size: min.enabled ? 15 : 20,
          ),
        ),
        SizedBox(width: min.enabled ? 9 : 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                uwuLabel(primary, enabled: _activePrefs.uwuModeEnabled),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: min.enabled ? 12.5 : 13.5,
                  fontWeight: FontWeight.w700,
                  color: titleColor,
                ),
              ),
              SizedBox(height: min.enabled ? 1 : 2),
              Text(
                uwuLabel(
                  'Felszereléshiány • ${subParts.join(' • ')} • $dayStr',
                  enabled: _activePrefs.uwuModeEnabled,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: min.enabled ? 10.5 : 11.5,
                  color: mutedMeta,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ],
    );

    if (grouped) {
      return Builder(
        builder: (cardCtx) => InkWell(
          key: ValueKey<String>('home-equipment-item-${item.uid}'),
          onTap: () => _openMissingEquipmentModal(
            item,
            sourceRect: captureSourceRect(cardCtx),
          ),
          borderRadius: min.cardRadius,
          child: Padding(
            padding: min.tilePadding,
            child: rowContent,
          ),
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.only(bottom: min.cardGap),
      child: Builder(
        builder: (cardCtx) => TactileBounce(
          pressedScale: 0.97,
          onTap: () => _openMissingEquipmentModal(
            item,
            sourceRect: captureSourceRect(cardCtx),
          ),
          child: SoftGlassCard(
            key: ValueKey<String>('home-equipment-item-${item.uid}'),
            prefs: _activePrefs,
            padding: min.tilePadding,
            borderRadius: min.cardRadius,
            child: rowContent,
          ),
        ),
      ),
    );
  }

  void _openMissingEquipmentModal(
    MissingEquipmentItem item, {
    Rect? sourceRect,
  }) {
    final orange = OledTheme.omissionPendingOrangeColor(
      Theme.of(context).brightness,
    );
    final teacherClean = _activePrefs.resolveTeacherName(item.teacher).trim();
    showFrostedModal(
      context: context,
      sourceRect: sourceRect,
      closeMode: _activePrefs.modalCloseMode,
      prefs: _activePrefs,
      categoryIcon: Icons.backpack_outlined,
      accentColor: orange,
      title: 'Felszereléshiány',
      subtitle: item.subjectName,
      badgeText: '!',
      badgeShape: BoxShape.circle,
      rows: [
        FrostedDetailRow(label: 'Tantárgy', value: item.subjectName),
        FrostedDetailRow(
          label: 'Dátum',
          value: DateFormat('yyyy. MM. dd. HH:mm').format(item.date.toLocal()),
        ),
        if (teacherClean.isNotEmpty)
          FrostedDetailRow(label: 'Tanár', value: teacherClean),
        if (item.note.trim().isNotEmpty)
          FrostedDetailRow(label: 'Megjegyzés', value: item.note.trim()),
      ],
    );
  }

  /// Compact, uniform grade card on Főoldal with translucent tinted badge,
  /// auto-capitalized topic-first hierarchy, and right-side average impact delta.
  Widget _buildGradeFeedCard(
    ThemeData theme,
    ColorScheme scheme,
    Grade grade, {
    GradeImpactDelta? impactDelta,
    bool grouped = false,
  }) {
    final badgeColor = OledTheme.gradeColor(grade.numericValue, _activePrefs);
    final badgeText = grade.numericValue?.toString() ??
        grade.shortStrValue ??
        (grade.strValue.isNotEmpty ? grade.strValue.substring(0, 1) : '?');

    final cleanTopic = OledTheme.capitalizeFirst(grade.topic ?? '');
    final hasTopic = cleanTopic.isNotEmpty;
    final rawModeOrType = (grade.mode?.description.trim().isNotEmpty == true)
        ? grade.mode!.description
        : grade.type.description;
    final modeOrType = OledTheme.capitalizeFirst(rawModeOrType);

    final subjectDisplay = _activePrefs.resolveSubjectName(
      grade.subject.name,
      grade.subject.uid,
    );
    final primaryTitle = hasTopic ? cleanTopic : subjectDisplay;
    final secondarySub = hasTopic ? subjectDisplay : modeOrType;
    final dateText = DateFormat('yyyy. MM. dd.').format(
      grade.recordedAt.toLocal(),
    );
    final weightPct =
        (grade.weightPercentage != null && grade.weightPercentage! > 0)
            ? grade.weightPercentage!
            : 100;
    final resolvedImpact = impactDelta ??
        SubjectGradeSummary.computeChronologicalGradeImpacts(
          _data?.allGrades ?? <Grade>[grade],
        )[SubjectGradeSummary.gradeImpactKey(grade)];

    final heroTag = 'home_grade_${grade.uid}';
    final settings = AppProvidersScope.maybeOf(context)?.settings;
    final min = MinimalistTokens.of(_activePrefs);

    Widget buildCard(bool isGlowing) {
      final acctKey = TokenStorageService.accountKeyForSession(_session);
      return ValueListenableBuilder<int>(
        valueListenable: SurpriseGradeTracker.instance.revision,
        builder: (context, _, _) {
          final isSurpriseConcealed =
              SurpriseGradeTracker.instance.isGradeConcealed(
            grade,
            prefs: _activePrefs,
            accountKey: acctKey,
          );
          final displayBadgeText = isSurpriseConcealed ? '?' : badgeText;
          final displayBadgeColor =
              isSurpriseConcealed ? scheme.primary : badgeColor;
          final rowContent = Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              BoomerangBadgeHero(
                tag: heroTag,
                child: TranslucentGradeBadge(
                  text: displayBadgeText,
                  color: displayBadgeColor,
                  size: min.enabled ? 28 : (isAndroidPlatform ? 44 : 40),
                  fontSize: min.enabled ? 13 : (isAndroidPlatform ? 18 : 16),
                  unifiedStyle: isAndroidPlatform && !min.enabled,
                ),
              ),
              SizedBox(width: min.enabled ? 9 : 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: isSurpriseConcealed
                      ? <Widget>[
                          Text(
                            uwuLabel(
                              'Meglepetés jegy',
                              enabled: _activePrefs.uwuModeEnabled,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontSize: min.enabled ? 12.5 : 13.5,
                              fontWeight: FontWeight.w800,
                              color: scheme.primary,
                            ),
                          ),
                          SizedBox(height: min.enabled ? 1 : 2),
                          Text(
                            uwuLabel(
                              'Koppints a felfedéshez! • $dateText',
                              enabled: _activePrefs.uwuModeEnabled,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontSize: min.enabled ? 10.5 : 11.5,
                              color: scheme.onSurface.withValues(alpha: 0.68),
                            ),
                          ),
                        ]
                      : <Widget>[
                          Text(
                            uwuLabel(
                              primaryTitle,
                              enabled: _activePrefs.uwuModeEnabled,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: min.enabled ? 12.5 : 13.5,
                              fontWeight: FontWeight.w700,
                              color: OledTheme.cardTitleColor(
                                scheme,
                                theme.brightness,
                              ),
                            ),
                          ),
                          SizedBox(height: min.enabled ? 1 : 2),
                          Text(
                            _activePrefs.devMommyModeEnabled
                                ? MommyHelper.shortGradeReaction(
                                    grade.numericValue,
                                  )
                                : uwuLabel(
                                    secondarySub,
                                    enabled: _activePrefs.uwuModeEnabled,
                                  ),
                            style: TextStyle(
                              fontSize: _activePrefs.devMommyModeEnabled
                                  ? 12.0
                                  : (min.enabled ? 10.5 : 11.5),
                              height:
                                  _activePrefs.devMommyModeEnabled ? 1.25 : null,
                              fontWeight: _activePrefs.devMommyModeEnabled
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: _activePrefs.devMommyModeEnabled
                                  ? const Color(0xFFF43F5E)
                                  : OledTheme.cardSubtitleColor(
                                      scheme,
                                      theme.brightness,
                                    ),
                            ),
                            softWrap: true,
                            maxLines: _activePrefs.devMommyModeEnabled ? 3 : 1,
                            overflow: _activePrefs.devMommyModeEnabled
                                ? TextOverflow.fade
                                : TextOverflow.ellipsis,
                          ),
                        ],
                ),
              ),
              if (!isSurpriseConcealed &&
                  ((resolvedImpact != null && resolvedImpact.isNumeric) ||
                      weightPct != 100)) ...[
                const SizedBox(width: 10),
                GradeImpactDeltaLabel(
                  impact: resolvedImpact,
                  weightPercentage: weightPct,
                ),
              ],
            ],
          );

          void onTapGrade(BuildContext cardCtx) {
            settings?.dismissGradeGlow(grade);
            if (isSurpriseConcealed) {
              showSurpriseGradeRevealModal(
                cardCtx,
                grade: grade,
                prefs: _activePrefs,
                accountKey: acctKey,
              );
              return;
            }
            final isDark = Theme.of(cardCtx).brightness == Brightness.dark;
            showGradeInspectionModal(
              cardCtx,
              grade,
              prefs: _activePrefs,
              heroTag: heroTag,
              impactDeltaText: resolvedImpact?.formattedDelta,
              impactDeltaColor: resolvedImpact?.resolveSemanticColor(isDark),
              sourceRect: captureSourceRect(cardCtx),
            );
          }

          if (grouped) {
            return GradeFirstSeenGlow(
              isGlowing: isGlowing,
              accentColor: displayBadgeColor,
              borderRadius: min.cardRadius,
              child: Builder(
                builder: (cardCtx) => InkWell(
                  onTap: () => onTapGrade(cardCtx),
                  borderRadius: min.cardRadius,
                  child: Padding(
                    padding: min.tilePadding,
                    child: rowContent,
                  ),
                ),
              ),
            );
          }

          return RepaintBoundary(
            child: Padding(
              padding: EdgeInsets.only(bottom: min.cardGap),
              child: Builder(
                builder: (cardCtx) => TactileBounce(
                  pressedScale: 0.97,
                  onTap: () => onTapGrade(cardCtx),
                  child: GradeFirstSeenGlow(
                    isGlowing: isGlowing,
                    accentColor: displayBadgeColor,
                    borderRadius: min.cardRadius,
                    child: SoftGlassCard(
                      prefs: _activePrefs,
                      padding: min.tilePadding,
                      borderRadius: min.cardRadius,
                      child: rowContent,
                    ),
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

  Widget _buildHomeworkFeedCard(
    ThemeData theme,
    ColorScheme scheme,
    Homework homework, {
    bool grouped = false,
  }) {
    final badgeBg = OledTheme.neutralBadgeSurface(scheme, theme.brightness);
    final badgeGlyph = OledTheme.neutralBadgeGlyph(scheme, theme.brightness);
    final titleColor = OledTheme.cardTitleColor(scheme, theme.brightness);
    final subtitleColor = OledTheme.cardSubtitleColor(scheme, theme.brightness);
    final mutedMeta = OledTheme.mutedMetadataColor(scheme, theme.brightness);
    final rawSubjectTitle = homework.subject.name.isNotEmpty
        ? homework.subject.name
        : homework.subjectName;
    final subjectTitle = widget.prefs.resolveSubjectName(
      rawSubjectTitle,
      homework.subject.uid,
    );
    final cleanText = Homework.stripHtmlTags(homework.description).trim();
    final previewText = cleanText.isEmpty ? uwu('Nincs leírás') : cleanText;
    final heroTag = 'home_hw_${homework.uid}';
    final isCompleted = _isHomeworkCompleted(homework);
    final min = MinimalistTokens.of(_activePrefs);

    final completedDimFactor = isCompleted ? 0.58 : 1.0;
    final effectiveTitleColor =
        titleColor.withValues(alpha: titleColor.a * completedDimFactor);
    final effectiveSubtitleColor =
        subtitleColor.withValues(alpha: subtitleColor.a * completedDimFactor);
    final effectiveBadgeBg =
        badgeBg.withValues(alpha: badgeBg.a * completedDimFactor);
    final effectiveBadgeGlyph =
        badgeGlyph.withValues(alpha: badgeGlyph.a * completedDimFactor);

    final hwBadgeSize = min.enabled ? 28.0 : (isAndroidPlatform ? 44.0 : 40.0);
    final isDark = theme.brightness == Brightness.dark;
    final hwTintBg = isCompleted
        ? effectiveBadgeBg
        : scheme.primary.withValues(alpha: 0.12);
    final hwTintFg = isCompleted ? effectiveBadgeGlyph : scheme.primary;
    final hwBorderColor = isCompleted
        ? (isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.06))
        : scheme.primary.withValues(alpha: 0.24);
    final effectiveHwIconSubject =
        rawSubjectTitle.isNotEmpty ? rawSubjectTitle : subjectTitle;
    final Widget hwBadge = BoomerangBadgeHero(
      tag: heroTag,
      child: SubjectIconBadge(
        key: ValueKey<String>('homework-card-subject-badge-${homework.uid}'),
        subjectName: effectiveHwIconSubject,
        categoryName: homework.subject.category.description,
        size: hwBadgeSize,
        iconSize: min.enabled ? 15.0 : 20.0,
        circular: true,
        showBorder: true,
        borderColor: hwBorderColor,
        backgroundColor: hwTintBg,
        glyphColor: hwTintFg,
      ),
    );

    final dueDateText = _formatFeedCardDate(homework.dueDate);

    final rowContent = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        hwBadge,
        SizedBox(width: min.enabled ? 9 : 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                uwuLabel(
                  subjectTitle,
                  enabled: _activePrefs.uwuModeEnabled,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: min.enabled ? 12.5 : 13.5,
                  fontWeight: FontWeight.w700,
                  color: effectiveTitleColor,
                  decoration: isCompleted ? TextDecoration.lineThrough : null,
                  decorationThickness: isCompleted ? 1.8 : null,
                ),
              ),
              SizedBox(height: min.enabled ? 1 : 2),
              Row(
                children: [
                  Flexible(
                    child: Text(
                      cleanText.isEmpty
                          ? uwuLabel(
                              'Nincs leírás',
                              enabled: _activePrefs.uwuModeEnabled,
                            )
                          : uwu(
                              previewText,
                              enabled: _activePrefs.uwuModeEnabled,
                            ),
                      style: TextStyle(
                        fontSize: min.enabled ? 10.5 : 11.5,
                        fontWeight: FontWeight.w500,
                        color: effectiveSubtitleColor,
                        decoration:
                            isCompleted ? TextDecoration.lineThrough : null,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    uwuLabel(
                      ' • Határidő: $dueDateText',
                      enabled: _activePrefs.uwuModeEnabled,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: min.enabled ? 10 : 11,
                      fontWeight: FontWeight.w500,
                      color: effectiveSubtitleColor,
                      decoration:
                          isCompleted ? TextDecoration.lineThrough : null,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 4),
        Tooltip(
          message: isCompleted
              ? uwu('Visszavonás (aktívvá tétel)')
              : uwu('Megjelölés készként'),
          child: InkResponse(
            radius: 20,
            onTap: () => _toggleHomeworkCompletion(homework, subjectTitle),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: Icon(
                  isCompleted
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  key: ValueKey<bool>(isCompleted),
                  size: 22,
                  color: isCompleted
                      ? badgeGlyph
                      : mutedMeta.withValues(alpha: 0.72),
                ),
              ),
            ),
          ),
        ),
      ],
    );

    void onTapHw(BuildContext cardCtx) => showHomeworkInspectionModal(
          cardCtx,
          homework,
          prefs: _activePrefs,
          heroTag: heroTag,
          isCompletedOverride: isCompleted,
          sourceRect: captureSourceRect(cardCtx),
        );

    if (grouped) {
      return Builder(
        builder: (cardCtx) => InkWell(
          onTap: () => onTapHw(cardCtx),
          borderRadius: min.cardRadius,
          child: Padding(
            padding: min.tilePadding,
            child: rowContent,
          ),
        ),
      );
    }

    return RepaintBoundary(
      child: Padding(
        padding: EdgeInsets.only(bottom: min.cardGap),
        child: Builder(
          builder: (cardCtx) => TactileBounce(
            pressedScale: 0.97,
            onTap: () => onTapHw(cardCtx),
            child: SoftGlassCard(
              prefs: _activePrefs,
              padding: min.tilePadding,
              borderRadius: min.cardRadius,
              child: rowContent,
            ),
          ),
        ),
      ),
    );
  }

  /// Announced exam / test card with full-width primary title, inline
  /// subtle accent date metadata line, and borderless circular icon.
  Widget _buildTestFeedCard(
    ThemeData theme,
    ColorScheme scheme,
    Test test, {
    bool grouped = false,
  }) {
    final examAccent = OledTheme.examAccentColor(theme.brightness);
    final examFg = OledTheme.semanticForeground(examAccent, theme.brightness);
    final titleColor = OledTheme.cardTitleColor(scheme, theme.brightness);
    final subtitleColor = OledTheme.cardSubtitleColor(scheme, theme.brightness);
    const shortWeekdaysHu = ['', 'H', 'K', 'Sze', 'Cs', 'P', 'Szo', 'V'];
    final testLocal = test.date.toLocal();
    final monthStr = _shortMonthsHu[(testLocal.month - 1).clamp(0, 11)];
    final weekdayShort = shortWeekdaysHu[testLocal.weekday.clamp(1, 7)];
    final inlineDate = OledTheme.capitalizeFirst(
      '$monthStr ${testLocal.day}. ($weekdayShort)',
    );
    final rawSubjectTitle =
        test.subject.name.isNotEmpty ? test.subject.name : test.subjectName;
    final subjectTitle = widget.prefs.resolveSubjectName(
      rawSubjectTitle,
      test.subject.uid,
    );
    final heroTag = 'home_test_${test.uid}';
    final cleanTheme = OledTheme.capitalizeFirst(test.theme ?? '');
    final cleanMethod = OledTheme.capitalizeFirst(test.method.description);
    final primaryTitle = cleanTheme.isNotEmpty
        ? cleanTheme
        : (cleanMethod.isNotEmpty ? cleanMethod : subjectTitle);
    final trailingMeta = test.lessonNumber > 0
        ? ' •\u00A0${test.lessonNumber}.\u00A0óra'
        : (cleanTheme.isNotEmpty && cleanMethod.isNotEmpty
            ? ' •\u00A0$cleanMethod'
            : '');
    final min = MinimalistTokens.of(_activePrefs);

    final isDark = theme.brightness == Brightness.dark;
    final examBadgeSize = min.enabled ? 28.0 : (isAndroidPlatform ? 44.0 : 40.0);
    final examBadgeBg = isDark
        ? const Color(0x14FFFFFF)
        : scheme.onSurface.withValues(alpha: 0.06);
    final examBadgeBorder = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.08);
    final examBadgeFg = scheme.onSurfaceVariant;
    final effectiveExamIconSubject =
        rawSubjectTitle.isNotEmpty ? rawSubjectTitle : subjectTitle;
    final examBadge = BoomerangBadgeHero(
      tag: heroTag,
      child: SubjectIconBadge(
        key: ValueKey<String>('exam-card-subject-badge-${test.uid}'),
        subjectName: effectiveExamIconSubject,
        categoryName: test.subject.category.description,
        size: examBadgeSize,
        iconSize: min.enabled ? 15.0 : 20.0,
        circular: true,
        showBorder: true,
        borderColor: examBadgeBorder,
        backgroundColor: examBadgeBg,
        glyphColor: examBadgeFg,
      ),
    );

    final metaStyle = TextStyle(
      fontSize: min.enabled ? 10.5 : 11.5,
      color: subtitleColor,
      fontWeight: FontWeight.w500,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    final rowContent = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        examBadge,
        SizedBox(width: min.enabled ? 9 : 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                uwuLabel(
                  primaryTitle,
                  enabled: _activePrefs.uwuModeEnabled,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: min.enabled ? 12.5 : 13.5,
                  fontWeight: FontWeight.w700,
                  color: titleColor,
                ),
              ),
              SizedBox(height: min.enabled ? 2 : 3),
              Text.rich(
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                TextSpan(
                  style: metaStyle,
                  children: [
                    TextSpan(
                      text: uwuLabel(
                        '$subjectTitle •\u00A0',
                        enabled: _activePrefs.uwuModeEnabled,
                      ),
                    ),
                    TextSpan(
                      text: uwuLabel(
                        inlineDate,
                        enabled: _activePrefs.uwuModeEnabled,
                      ),
                      style: TextStyle(
                        color: examFg.withValues(alpha: 0.92),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (trailingMeta.isNotEmpty)
                      TextSpan(
                        text: uwuLabel(
                          trailingMeta,
                          enabled: _activePrefs.uwuModeEnabled,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );

    void onTapTest(BuildContext cardCtx) => showTestInspectionModal(
          cardCtx,
          test,
          prefs: _activePrefs,
          heroTag: heroTag,
          sourceRect: captureSourceRect(cardCtx),
        );

    if (grouped) {
      return Builder(
        builder: (cardCtx) => InkWell(
          onTap: () => onTapTest(cardCtx),
          borderRadius: min.cardRadius,
          child: Padding(
            padding: min.tilePadding,
            child: rowContent,
          ),
        ),
      );
    }

    return RepaintBoundary(
      child: Padding(
        padding: EdgeInsets.only(bottom: min.cardGap),
        child: Builder(
          builder: (cardCtx) => TactileBounce(
            pressedScale: 0.97,
            onTap: () => onTapTest(cardCtx),
            child: SoftGlassCard(
              prefs: _activePrefs,
              padding: min.tilePadding,
              borderRadius: min.cardRadius,
              child: rowContent,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildErrorCard(ThemeData theme, String error) {
    return TintaErrorState(
      error: error,
      prefs: _activePrefs,
      compact: _data != null,
      onRetry: () => _loadDashboard(silentIfCached: false),
    );
  }

  Widget _buildEmptyStateCard(
    ThemeData theme,
    ColorScheme scheme, {
    required IconData icon,
    required String message,
  }) {
    return SoftGlassCard(
      prefs: _activePrefs,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      borderRadius: OledTheme.cardRadius,
      child: Row(
        children: [
          Icon(icon, color: scheme.onSurface.withValues(alpha: 0.54)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              uwu(message, enabled: _activePrefs.uwuModeEnabled),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurface.withValues(alpha: 0.72),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CollapsibleFeedItem extends StatelessWidget {
  final bool visible;
  final Widget child;

  const _CollapsibleFeedItem({
    super.key,
    required this.visible,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: visible ? 1.0 : 0.0),
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      builder: (context, t, builtChild) {
        final clamped = t.clamp(0.0, 1.0);
        return IgnorePointer(
          ignoring: !visible,
          child: ExcludeSemantics(
            excluding: clamped <= 0.001 && !visible,
            child: ClipRect(
              clipBehavior: clamped < 0.999 ? Clip.hardEdge : Clip.none,
              child: Align(
                alignment: Alignment.topCenter,
                heightFactor: clamped,
                child: Opacity(
                  opacity: clamped,
                  child: Transform.translate(
                    offset: Offset(0, (1.0 - clamped) * -8.0),
                    child: builtChild,
                  ),
                ),
              ),
            ),
          ),
        );
      },
      child: child,
    );
  }
}

class _FunFactMinimalistDialog extends StatefulWidget {
  final String initialFact;
  final UserProfilePrefs prefs;
  final Future<String> Function() onNextFact;

  const _FunFactMinimalistDialog({
    required this.initialFact,
    required this.prefs,
    required this.onNextFact,
  });

  @override
  State<_FunFactMinimalistDialog> createState() =>
      _FunFactMinimalistDialogState();
}

class _FunFactMinimalistDialogState extends State<_FunFactMinimalistDialog> {
  late String _currentFact = widget.initialFact;
  int _factRevision = 0;
  bool _copied = false;
  Timer? _copiedResetTimer;

  @override
  void dispose() {
    _copiedResetTimer?.cancel();
    super.dispose();
  }

  Future<void> _handleNext() async {
    final next = await widget.onNextFact();
    if (!mounted || next.trim().isEmpty) return;
    _copiedResetTimer?.cancel();
    setState(() {
      _currentFact = next;
      _factRevision++;
      _copied = false;
    });
  }

  Future<void> _handleCopy() async {
    HapticFeedback.lightImpact();
    await Clipboard.setData(ClipboardData(text: _currentFact));
    if (!mounted) return;
    _copiedResetTimer?.cancel();
    setState(() => _copied = true);
    _copiedResetTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) {
        setState(() => _copied = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final min = MinimalistTokens.of(widget.prefs);
    final uwuOn = widget.prefs.uwuModeEnabled;
    final useBlur = resolveLiquidGlassEnabled(widget.prefs) && !min.enabled;

    final fillColor = isDark
        ? (useBlur
            ? const Color(0xFF12151E).withValues(alpha: 0.80)
            : const Color(0xFF14161D))
        : (useBlur
            ? Colors.white.withValues(alpha: 0.86)
            : Colors.white);
    final borderColor =
        scheme.onSurface.withValues(alpha: isDark ? 0.14 : 0.09);

    final cardContent = Container(
      key: const ValueKey<String>('home-fun-fact-dialog'),
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
      decoration: BoxDecoration(
        color: fillColor,
        borderRadius: BorderRadius.circular(min.enabled ? 18 : 26),
        border: Border.all(color: borderColor, width: 1.0),
        boxShadow: min.enabled
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.12),
                  blurRadius: 32,
                  offset: const Offset(0, 14),
                ),
              ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.auto_awesome_rounded,
                  size: 15,
                  color: scheme.primary,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  uwuLabel('Haszontalan fun fact', enabled: uwuOn),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.15,
                    color: scheme.onSurface.withValues(alpha: 0.62),
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey<String>('home-fun-fact-close-btn'),
                tooltip: uwuLabel('Bezárás', enabled: uwuOn),
                visualDensity: VisualDensity.compact,
                splashRadius: 18,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                onPressed: () => Navigator.of(context).pop(),
                icon: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: scheme.onSurface.withValues(alpha: 0.56),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: child,
            ),
            child: Text(
              _currentFact,
              key: ValueKey<String>(
                'home-fun-fact-dialog-text-$_factRevision-$_currentFact',
              ),
              style: theme.textTheme.bodyLarge?.copyWith(
                fontSize: 16.5,
                height: 1.44,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.15,
                color: scheme.onSurface,
              ),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: TactileBounce(
                  pressedScale: 0.96,
                  onTap: _handleNext,
                  child: Container(
                    key: const ValueKey<String>('home-fun-fact-next-btn'),
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(
                        alpha: isDark ? 0.18 : 0.12,
                      ),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: scheme.primary.withValues(alpha: 0.34),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.shuffle_rounded,
                          size: 16,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 7),
                        Flexible(
                          child: Text(
                            uwuLabel('Következő', enabled: uwuOn),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: scheme.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TactileBounce(
                  pressedScale: 0.96,
                  onTap: _handleCopy,
                  child: AnimatedContainer(
                    key: const ValueKey<String>('home-fun-fact-copy-btn'),
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: _copied
                          ? const Color(0xFF10B981)
                              .withValues(alpha: isDark ? 0.20 : 0.13)
                          : scheme.onSurface
                              .withValues(alpha: isDark ? 0.08 : 0.06),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: _copied
                            ? const Color(0xFF10B981).withValues(alpha: 0.44)
                            : scheme.onSurface
                                .withValues(alpha: isDark ? 0.14 : 0.10),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          _copied
                              ? Icons.check_rounded
                              : Icons.copy_rounded,
                          size: 15.5,
                          color: _copied
                              ? const Color(0xFF10B981)
                              : scheme.onSurface.withValues(alpha: 0.82),
                        ),
                        const SizedBox(width: 7),
                        Flexible(
                          child: Text(
                            uwuLabel(
                              _copied ? 'Másolva!' : 'Másolás',
                              enabled: uwuOn,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: _copied
                                  ? const Color(0xFF10B981)
                                  : scheme.onSurface.withValues(alpha: 0.84),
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
        ],
      ),
    );

    final radius = BorderRadius.circular(min.enabled ? 18 : 26);
    final surfaced = (useBlur && NativeIosLiquidGlassSurface.shouldUseNativeView)
        ? ClipRRect(
            borderRadius: radius,
            child: Stack(
              fit: StackFit.passthrough,
              children: [
                Positioned.fill(
                  child: NativeIosLiquidGlassSurface(
                    borderRadius: radius,
                    tintColor: Theme.of(context).colorScheme.primary,
                    tintOpacity: 0.15,
                    isDark: Theme.of(context).brightness == Brightness.dark,
                    isOled: OledTheme.isPureOledTheme(Theme.of(context)),
                  ),
                ),
                cardContent,
              ],
            ),
          )
        : cardContent;

    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Material(
              type: MaterialType.transparency,
              child: surfaced,
            ),
          ),
        ),
      ),
    );
  }
}
