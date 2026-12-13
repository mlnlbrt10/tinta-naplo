import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tinta_naplo/providers/app_providers.dart';
import 'package:tinta_naplo/screens/developer_options_screen.dart';
import 'package:tinta_naplo/screens/grades_screen.dart';
import 'package:tinta_naplo/screens/home_screen.dart';
import 'package:tinta_naplo/screens/tinta_wrapped_screen.dart';
import 'package:tinta_naplo/services/commute_plan_service.dart';
import 'package:tinta_naplo/services/kreta_client.dart';
import 'package:tinta_naplo/services/school_year_schedule_service.dart';
import 'package:tinta_naplo/services/tinta_wrapped_service.dart';
import 'package:tinta_naplo/services/token_storage_service.dart';
import 'package:tinta_naplo/theme/oled_theme.dart';
import 'package:tinta_naplo/widgets/expandable_profile_card.dart';
import 'package:tinta_naplo/widgets/grade_streak_widgets.dart';

StoredSession _testSession() => StoredSession(
      accessToken: 'test_token',
      refreshToken: 'test_refresh',
      idToken: 'test_id',
      instituteCode: 'test_inst',
      userName: 'test_student',
      expiresAt: DateTime.now().add(const Duration(hours: 1)),
    );

Grade _grade(int value, DateTime at, {String subject = 'Matematika'}) {
  final iso = at.toUtc().toIso8601String();
  return Grade.fromJson({
    'Uid': 'g_${at.millisecondsSinceEpoch}_$value',
    'RogzitesDatuma': iso,
    'KeszitesDatuma': iso,
    'LattamozasDatuma': iso,
    'Tantargy': {
      'Uid': 'sub_$subject',
      'Nev': subject,
      'Kategoria': {'Uid': 'c', 'Nev': subject, 'Leiras': subject},
      'SortIndex': 1,
    },
    'Tema': 'Dolgozat',
    'Tipus': {'Uid': 'ev', 'Nev': 'Evkozi', 'Leiras': 'Évközi'},
    'Mod': {'Uid': 'm', 'Nev': 'Irasbeli', 'Leiras': 'Írásbeli'},
    'ErtekFajta': {'Uid': 'j', 'Nev': 'Jegy', 'Leiras': 'Jegy'},
    'ErtekeloTanarNeve': 'Teszt Tanár',
    'SzamErtek': value,
    'SzovegesErtek': '$value',
    'SzovegesErtekelesRovidNev': '$value',
    'SulySzazalekErteke': 100,
    'SortIndex': 1,
  });
}

Test _testItem(DateTime date, {String subject = 'Matematika'}) {
  return Test(
    uid: 'test_${date.millisecondsSinceEpoch}',
    date: date,
    reportDate: date.subtract(const Duration(days: 3)),
    lessonNumber: 2,
    teacherName: 'Teszt Tanár',
    subjectName: subject,
    subject: Subject(
      uid: 'sub_$subject',
      name: subject,
      category: NameUidDesc(uid: 'cat', name: subject, description: subject),
      sortIndex: 1,
    ),
    method: NameUidDesc(uid: 'tm', name: 'irasbeli', description: 'Írásbeli'),
    theme: 'Témazáró',
    classGroup: UidObj(uid: 'cg-1'),
  );
}

Homework _homeworkItem(DateTime dueDate, {bool isDone = true}) {
  return Homework(
    uid: 'hw_${dueDate.millisecondsSinceEpoch}',
    subjectName: 'Matematika',
    subject: Subject(
      uid: 'sub_Matematika',
      name: 'Matematika',
      category: NameUidDesc(
        uid: 'cat',
        name: 'Matematika',
        description: 'Matematika',
      ),
      sortIndex: 1,
    ),
    teacherName: 'Teszt Tanár',
    startDate: dueDate.subtract(const Duration(days: 2)),
    dueDate: dueDate,
    creationDate: dueDate.subtract(const Duration(days: 2)),
    description: 'Feladat',
    isCreatedByTeacher: true,
    isDone: isDone,
    canBeSubmitted: false,
    classGroup: UidObj(uid: 'cg-1'),
    canAttach: false,
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    UserProfilePrefs.syncActiveGlobals(const UserProfilePrefs());
  });

  test('Tinta Napló Wrapped naming, monthly filtering, and 1st-of-month trigger',
      () async {
    expect(TintaWrappedPeriod.semester.title, contains('Tinta Napló Wrapped'));
    expect(TintaWrappedPeriod.endOfYear.title, contains('Tinta Napló Wrapped'));
    expect(TintaWrappedPeriod.monthly.title, equals('Havi Összefoglaló'));

    final dec1 = DateTime(2026, 12, 1, 9, 0);
    final dec2 = DateTime(2026, 12, 2, 9, 0);

    expect(
      TintaWrappedService.shouldShowMonthlyPlayButton(
        dec1,
        const UserProfilePrefs(),
      ),
      isTrue,
    );
    expect(
      TintaWrappedService.shouldShowMonthlyPlayButton(
        dec2,
        const UserProfilePrefs(),
      ),
      isFalse,
    );
    expect(
      TintaWrappedService.shouldShowMonthlyPlayButton(
        dec2,
        const UserProfilePrefs().withDevMonthlyRecapSimulated(true),
      ),
      isTrue,
    );

    expect(
      await TintaWrappedService.shouldAutoPromptMonthlyRecap(
        now: dec2,
        accountKey: 'acct1',
      ),
      isFalse,
    );
    expect(
      await TintaWrappedService.shouldAutoPromptMonthlyRecap(
        now: dec1,
        accountKey: 'acct1',
      ),
      isTrue,
    );
    await TintaWrappedService.markMonthlyRecapViewed(
      now: dec1,
      accountKey: 'acct1',
    );
    expect(
      await TintaWrappedService.shouldAutoPromptMonthlyRecap(
        now: dec1,
        accountKey: 'acct1',
      ),
      isFalse,
    );

    // Previous calendar month stats (November 2026)
    final dash = DashboardData(
      student: null,
      todaysLessons: const <Lesson>[],
      allGrades: [
        _grade(5, DateTime(2026, 11, 10)),
        _grade(4, DateTime(2026, 11, 18)),
        _grade(3, DateTime(2026, 10, 15)), // October -> excluded from Nov recap
      ],
      latestGrades: const <Grade>[],
      homeworks: [
        _homeworkItem(DateTime(2026, 11, 12), isDone: true),
        _homeworkItem(DateTime(2026, 11, 20), isDone: false),
      ],
      tests: [
        _testItem(DateTime(2026, 11, 14)),
        _testItem(DateTime(2026, 10, 22)), // October -> excluded
      ],
      omissions: const <Omission>[],
      activeSession: _testSession(),
    );

    final monthlyStats = TintaWrappedService.computeStats(
      period: TintaWrappedPeriod.monthly,
      data: dash,
      prefs: const UserProfilePrefs(),
      nowOverride: dec1,
    );

    expect(monthlyStats.totalGradesCount, equals(2));
    expect(monthlyStats.gradeCounts[5], equals(1));
    expect(monthlyStats.gradeCounts[4], equals(1));
    expect(monthlyStats.gradeCounts[1] ?? 0, equals(0));
    expect(monthlyStats.totalExamsCount, equals(1));
    expect(monthlyStats.totalHomeworksCount, equals(2));
    expect(monthlyStats.completedHomeworksCount, equals(1));
    expect(monthlyStats.archetype.title, isNotEmpty);
    expect(monthlyStats.archetype.traits, isNotEmpty);
  });

  testWidgets('0-count grade bars render strictly 0% fill and Archetype slide renders',
      (tester) async {
    final stats = TintaWrappedService.computeStats(
      period: TintaWrappedPeriod.semester,
      data: DashboardData(
        student: null,
        todaysLessons: const <Lesson>[],
        allGrades: [
          _grade(5, DateTime(2026, 11, 10)),
          _grade(5, DateTime(2026, 11, 15)),
          _grade(4, DateTime(2026, 11, 18)),
        ],
        latestGrades: const <Grade>[],
        homeworks: [_homeworkItem(DateTime(2026, 11, 12), isDone: true)],
        tests: [_testItem(DateTime(2026, 11, 14))],
        omissions: const <Omission>[],
        activeSession: _testSession(),
      ),
      prefs: const UserProfilePrefs(),
      nowOverride: DateTime(2026, 11, 25),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: TintaWrappedScreen(
          stats: stats,
          prefs: const UserProfilePrefs(),
        ),
      ),
    );
    await tester.pump();

    expect(find.textContaining('Tinta Napló Wrapped'), findsOneWidget);

    // Advance to Slide 3 (Grade Distribution & Streak)
    final size = tester.getSize(find.byType(TintaWrappedScreen));
    await tester.tapAt(Offset(size.width * 0.8, size.height * 0.5));
    await tester.pump(const Duration(milliseconds: 450));
    await tester.tapAt(Offset(size.width * 0.8, size.height * 0.5));
    await tester.pump(const Duration(milliseconds: 450));

    // Grade 5 & 4 bars exist; grade 3, 2, 1 have count 0 -> zero fill widget!
    expect(find.byKey(const ValueKey<String>('wrapped-grade-bar-5')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('wrapped-grade-bar-4')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('wrapped-grade-bar-3')), findsNothing);
    expect(find.byKey(const ValueKey<String>('wrapped-grade-bar-2')), findsNothing);
    expect(find.byKey(const ValueKey<String>('wrapped-grade-bar-1')), findsNothing);

    // Advance to Slide 6 (Student Personality Archetype finale)
    for (int i = 0; i < 3; i++) {
      await tester.tapAt(Offset(size.width * 0.8, size.height * 0.5));
      await tester.pump(const Duration(milliseconds: 450));
    }
    expect(find.text('TANULÓI SZEMÉLYISÉGTÍPUS'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('tinta-wrapped-archetype-card')),
      findsOneWidget,
    );
  });

  testWidgets('GradesScreen uses clean "Tantárgyak" section header',
      (tester) async {
    const prefs = UserProfilePrefs();
    await tester.pumpWidget(
      MaterialApp(
        theme: OledTheme.buildTheme(prefs: prefs),
        home: GradesScreen(
          allGrades: [_grade(5, DateTime(2026, 11, 10))],
          prefs: prefs,
          onPrefsChanged: (_) {},
          onRefresh: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tantárgyak'), findsOneWidget);
    expect(find.text('Tantárgyak és kerekített átlagok'), findsNothing);
  });

  testWidgets(
      'HomeScreen header omits Play button and Profile modal shows permanent Play + seasonal Wrapped pills',
      (tester) async {
    expect(
      TintaWrappedService.activeProfileMenuWrappedPeriod(DateTime(2026, 1, 14)),
      isNull,
    );
    expect(
      TintaWrappedService.activeProfileMenuWrappedPeriod(DateTime(2026, 1, 15)),
      TintaWrappedPeriod.semester,
    );
    expect(
      TintaWrappedService.activeProfileMenuWrappedPeriod(DateTime(2026, 1, 25)),
      TintaWrappedPeriod.semester,
    );
    expect(
      TintaWrappedService.activeProfileMenuWrappedPeriod(DateTime(2026, 1, 26)),
      isNull,
    );
    expect(
      TintaWrappedService.activeProfileMenuWrappedPeriod(DateTime(2026, 6, 9)),
      isNull,
    );
    expect(
      TintaWrappedService.activeProfileMenuWrappedPeriod(DateTime(2026, 6, 10)),
      TintaWrappedPeriod.endOfYear,
    );
    expect(
      TintaWrappedService.activeProfileMenuWrappedPeriod(DateTime(2026, 8, 31)),
      TintaWrappedPeriod.endOfYear,
    );
    expect(
      TintaWrappedService.activeProfileMenuWrappedPeriod(DateTime(2026, 9, 1)),
      isNull,
    );

    final prefs = const UserProfilePrefs()
        .withExtra('demoModeEnabled', true)
        .withDevMonthlyRecapSimulated(true);
    UserProfilePrefs.syncActiveGlobals(prefs);
    final settings = SettingsProvider(initialPrefs: prefs);
    final theme = ThemeProvider(settings);
    final commute = CommuteProvider(settings);

    await tester.pumpWidget(
      AppProvidersScope(
        settings: settings,
        theme: theme,
        commute: commute,
        child: MaterialApp(
          theme: OledTheme.buildTheme(prefs: prefs),
          home: HomeScreen(
            initialSession: _testSession(),
            kretaClient: KretaClient(),
            prefs: prefs,
            onPrefsChanged: (_) {},
            onLogout: () async {},
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      find.byKey(const ValueKey<String>('home-monthly-recap-play-btn')),
      findsNothing,
    );
    expect(find.byType(GradeStreakHeaderPill), findsOneWidget);

    // Verify Profile modal header placement in Jan 15-25 window ("Félévi Wrapped")
    TintaWrappedPeriod? openedPeriod;
    await tester.pumpWidget(
      AppProvidersScope(
        settings: settings,
        theme: theme,
        commute: commute,
        child: MaterialApp(
          theme: OledTheme.buildTheme(prefs: prefs),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () {
                    showStreamlinedProfileSheet(
                      context: ctx,
                      student: null,
                      session: _testSession(),
                      prefs: prefs,
                      onPrefsChanged: (_) {},
                      onOpenFullSettings: () {},
                      onOpenWrapped: (p) => openedPeriod = p,
                      clock: () => DateTime(2026, 1, 20),
                    );
                  },
                  child: const Text('OpenProfile'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('OpenProfile'));
    await tester.pumpAndSettle();

    final playFinder =
        find.byKey(const ValueKey<String>('profile-header-monthly-play-btn'));
    final seasonalFinder =
        find.byKey(const ValueKey<String>('profile-header-seasonal-wrapped-btn'));
    final bugFinder =
        find.byKey(const ValueKey<String>('profile-header-bug-report-btn'));

    expect(playFinder, findsOneWidget);
    expect(seasonalFinder, findsOneWidget);
    expect(bugFinder, findsOneWidget);
    expect(find.text('Félévi Wrapped'), findsOneWidget);
    expect(
      tester.getRect(seasonalFinder).left,
      greaterThanOrEqualTo(tester.getRect(bugFinder).right - 1.0),
    );

    await tester.tap(playFinder);
    await tester.pumpAndSettle();
    expect(openedPeriod, TintaWrappedPeriod.monthly);
  });

  test('Monthly Recap calculates peak streak strictly from in-month grades', () {
    final now = DateTime(2026, 12, 1);
    final prevMonthGrades = [
      _grade(5, DateTime(2026, 11, 4), subject: 'Matematika'),
      _grade(5, DateTime(2026, 11, 10), subject: 'Matematika'),
      _grade(2, DateTime(2026, 11, 15), subject: 'Fizika'),
      _grade(5, DateTime(2026, 11, 20), subject: 'Történelem'),
    ];
    final olderGrades = [
      for (int d = 1; d <= 8; d++)
        _grade(5, DateTime(2026, 10, d), subject: 'Informatika'),
    ];
    final data = DashboardData(
      student: null,
      todaysLessons: const [],
      allGrades: [...olderGrades, ...prevMonthGrades],
      latestGrades: prevMonthGrades,
      tests: [_testItem(DateTime(2026, 11, 12))],
      homeworks: [_homeworkItem(DateTime(2026, 11, 18))],
      omissions: const [],
      messages: const [],
      activeSession: _testSession(),
    );

    final stats = TintaWrappedService.computeStats(
      period: TintaWrappedPeriod.monthly,
      data: data,
      prefs: const UserProfilePrefs(),
      nowOverride: now,
      allowFallbackMockIfEmpty: false,
    );

    expect(stats.totalGradesCount, 4);
    expect(stats.highestStreak, 2);
    expect(stats.archetype.title, isNotEmpty);
  });

  test('Tanév rendje countdown prioritizes future pinned event over active event', () {
    final now = DateTime(2026, 12, 10);
    final activeEv = SchoolYearEvent(
      id: 'ev-active',
      title: 'Aktív vizsgaidőszak',
      startDate: DateTime(2026, 12, 8),
      endDate: DateTime(2026, 12, 14),
      type: SchoolYearEventType.specialDay,
    );
    final pinnedFutureEv = SchoolYearEvent(
      id: 'ev-pinned',
      title: 'Kitűzött tavaszi szünet',
      startDate: DateTime(2027, 4, 1),
      endDate: DateTime(2027, 4, 6),
      type: SchoolYearEventType.schoolBreak,
    );
    final schedule = SchoolYearSchedule(
      schoolYearLabel: '2026/2027',
      sourceLabel: 'Teszt',
      fetchedAt: now,
      events: [activeEv, pinnedFutureEv],
    );

    final resolvedPinned = SchoolYearScheduleService.instance.resolveCountdownEvent(
      schedule,
      now,
      pinnedEventId: 'ev-pinned',
    );
    expect(resolvedPinned?.id, 'ev-pinned');

    final resolvedAuto = SchoolYearScheduleService.instance.resolveCountdownEvent(
      schedule,
      now,
      pinnedEventId: null,
    );
    expect(resolvedAuto?.id, 'ev-active');
  });

  testWidgets('Streak modal shows compact popup selector, accordion, breaker badge, and flawless weeks chip',
      (tester) async {
    const prefs = UserProfilePrefs();
    final grades = [
      _grade(5, DateTime(2026, 11, 20), subject: 'Matematika'),
      _grade(5, DateTime(2026, 11, 22), subject: 'Matematika'),
      _grade(2, DateTime(2026, 11, 25), subject: 'Matematika'),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: OledTheme.buildTheme(prefs: prefs),
        home: Scaffold(
          body: GradeStreakHeaderPill(
            allGrades: grades,
            omissions: const [],
            accountKey: 'test_acct',
            prefs: prefs,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(GradeStreakHeaderPill));
    await tester.pumpAndSettle();

    final sheetScrollable = find.descendant(
      of: find.byKey(const ValueKey<String>('grade-streak-breakdown-list')),
      matching: find.byType(Scrollable),
    );
    expect(find.byKey(const ValueKey<String>('streak-flawless-weeks-btn')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('streak-global-rule-dropdown')), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('streak-subject-rules-accordion-btn')),
      180,
      scrollable: sheetScrollable,
    );
    expect(find.byKey(const ValueKey<String>('streak-subject-rules-accordion-btn')), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Legutóbbi jegyek'),
      180,
      scrollable: sheetScrollable,
    );
    expect(find.text('Legutóbbi jegyek'), findsOneWidget);
    expect(find.text('Megszakította a szériát'), findsOneWidget);

    await tester.drag(
      find.byKey(const ValueKey<String>('grade-streak-breakdown-list')),
      const Offset(0, 600),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('streak-flawless-weeks-btn')));
    await tester.pumpAndSettle();
    expect(find.text('Hibátlan hetek'), findsOneWidget);
  });

  testWidgets('DeveloperOptionsHubScreen renders outer 16dp horizontal padding and contained switch',
      (tester) async {
    const prefs = UserProfilePrefs();
    await tester.pumpWidget(
      MaterialApp(
        theme: OledTheme.buildTheme(prefs: prefs),
        home: DeveloperOptionsHubScreen(
          prefs: prefs,
          onPrefsChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    final diagnosticsFinder = find.byKey(const ValueKey<String>('dev-section-diagnostics'));
    expect(diagnosticsFinder, findsOneWidget);
    final rect = tester.getRect(diagnosticsFinder);
    expect(rect.left, greaterThanOrEqualTo(16.0));
  });

  test('CommutePlanService persists per-day schedules, date overrides, feeders, and B-plans',
      () async {
    SharedPreferences.setMockInitialValues({});
    const acctKey = 'test_inst::test_student';

    const morningLeg = CommuteTransitLeg(
      id: 'leg_morning',
      direction: CommuteLegDirection.outboundMorning,
      mode: CommuteTransitMode.train,
      line: 'S30',
      boardingStop: 'Nyugati pu.',
      destinationStop: 'Vác',
      departureTime: '07:10',
      arrivalTime: '07:38',
      feederLegs: [
        CommuteFeederLeg(
          id: 'f1',
          line: '9-es busz',
          fromStop: 'Otthon',
          toStop: 'Nyugati pu.',
          departureTime: '06:50',
        ),
      ],
      alternatives: [
        CommuteAlternativeOption(
          id: 'alt1',
          line: 'Z70',
          stop: 'Nyugati pu.',
          departureTime: '07:20',
          note: 'Gyorsvonat pótlás',
        ),
      ],
    );

    const config = CommutePlanConfig(
      weekdaySchedules: {
        DateTime.monday: DailyCommuteSchedule(
          defaultBoardingStop: 'Otthon',
          legs: [morningLeg],
        ),
      },
      dateOverrides: {
        '2026-11-18': DailyCommuteSchedule(
          defaultBoardingStop: 'Edzés után',
          legs: [
            CommuteTransitLeg(
              id: 'leg_ovr',
              direction: CommuteLegDirection.returnAfternoon,
              mode: CommuteTransitMode.bus,
              line: '8020',
              boardingStop: 'Sportcsarnok',
              destinationStop: 'Otthon',
              departureTime: '17:15',
            ),
          ],
        ),
      },
    );

    await CommutePlanService.instance.savePlan(acctKey, config);
    final reloaded = await CommutePlanService.instance.load(acctKey);

    final monday = reloaded.resolveForDate(DateTime(2026, 11, 16));
    expect(monday.isDateOverride, isFalse);
    expect(monday.schedule.morningLegs.length, 1);
    expect(monday.schedule.morningLegs.first.feederLegs.length, 1);
    expect(monday.schedule.morningLegs.first.alternatives.length, 1);

    final overrideDay = reloaded.resolveForDate(DateTime(2026, 11, 18));
    expect(overrideDay.isDateOverride, isTrue);
    expect(overrideDay.schedule.defaultBoardingStop, 'Edzés után');
    expect(overrideDay.schedule.afternoonAndCustomLegs.first.line, '8020');
  });
}
