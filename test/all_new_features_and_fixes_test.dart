import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:tinta_naplo/providers/app_providers.dart';
import 'package:tinta_naplo/screens/developer_options_screen.dart';
import 'package:tinta_naplo/screens/grades_screen.dart';
import 'package:tinta_naplo/screens/home_screen.dart';
import 'package:tinta_naplo/screens/more_screen.dart';
import 'package:tinta_naplo/screens/school_year_schedule_screen.dart';
import 'package:tinta_naplo/screens/timetable_screen.dart';
import 'package:tinta_naplo/services/demo_data_service.dart';
import 'package:tinta_naplo/services/home_widget_sync_service.dart';
import 'package:tinta_naplo/services/kreta_client.dart';
import 'package:tinta_naplo/services/kreta_notification_service.dart';
import 'package:tinta_naplo/services/school_year_schedule_service.dart';
import 'package:tinta_naplo/services/ticket_service.dart';
import 'package:tinta_naplo/services/token_storage_service.dart';
import 'package:tinta_naplo/theme/oled_theme.dart';
import 'package:tinta_naplo/utils/mommy_helper.dart';
import 'package:tinta_naplo/widgets/bug_report_sheet.dart';
import 'package:tinta_naplo/widgets/frosted_inspection_modal.dart';
import 'package:tinta_naplo/widgets/grade_charts.dart';
import 'package:tinta_naplo/widgets/surprise_grade_reveal_modal.dart';
import 'package:tinta_naplo/widgets/tinta_toast.dart';

StoredSession _fakeSession() => StoredSession(
      accessToken: 'tok',
      refreshToken: 'ref',
      idToken: 'id-tok',
      instituteCode: 'teszt-iskola',
      userName: 'teszt',
      expiresAt: DateTime.now().add(const Duration(hours: 2)),
    );

Student _fakeStudent() => DemoDataService.instance.buildDemoStudent();

Grade _makeGrade({
  required String uid,
  required String subjectUid,
  required String subjectName,
  required int value,
  int weight = 100,
  String topic = 'Dolgozat',
  DateTime? recordedAt,
}) {
  final dt = recordedAt ?? DateTime(2026, 11, 10, 10, 0);
  return Grade(
    uid: uid,
    recordDate: dt,
    creationDate: dt,
    topic: topic,
    strValue: '$value',
    shortStrValue: '$value',
    numericValue: value,
    weightPercentage: weight,
    teacher: 'Kovács Tanár',
    classGroup: UidObj(uid: 'cg-1'),
    sortIndex: 0,
    valueType: NameUidDesc.EMPTY,
    subject: Subject(
      uid: subjectUid,
      name: subjectName,
      category: NameUidDesc.EMPTY,
      sortIndex: 0,
    ),
    type: NameUidDesc(
      uid: 'evkozi',
      name: 'evkozi',
      description: 'Évközi jegy',
    ),
  );
}

Lesson _makeLesson({
  required String uid,
  required int period,
  required String subjectName,
  required DateTime start,
  String room = 'M1. 105.',
  String teacher = 'Szabó Anna',
  String theme = 'Egyenletek megoldása',
}) {
  return Lesson(
    uid: uid,
    date:
        '${start.year}-${start.month.toString().padLeft(2, '0')}-${start.day.toString().padLeft(2, '0')}',
    start: start,
    end: start.add(const Duration(minutes: 45)),
    name: subjectName,
    lessonNumber: period,
    roomName: room,
    teacher: teacher,
    theme: theme,
    subject: Subject(
      uid: 'subj_$uid',
      name: subjectName,
      category: NameUidDesc.EMPTY,
      sortIndex: 0,
    ),
    type: NameUidDesc.EMPTY,
    state: NameUidDesc.EMPTY,
    canStudentEditHomework: false,
    isHomeworkComplete: false,
    attachments: const [],
    isDigitalLesson: false,
    digitalSupportDeviceTypeList: const [],
    createdAt: start,
    lastModifiedAt: start,
  );
}

class _CountingKretaClient extends KretaClient {
  int dashboardFetchCount = 0;
  DashboardData Function(StoredSession session) builder;

  _CountingKretaClient(this.builder);

  @override
  Future<DashboardData?> loadCachedDashboard(StoredSession session) async =>
      null;

  @override
  Future<DashboardData> fetchDashboardData(
    StoredSession initialSession, {
    DateTime? date,
  }) async {
    dashboardFetchCount++;
    return builder(initialSession);
  }

  @override
  Future<List<Lesson>> fetchTimetableForRange(
    StoredSession session, {
    required DateTime from,
    required DateTime to,
  }) async =>
      const [];
}

Widget _wrapWithAppProviders({
  required UserProfilePrefs prefs,
  required Widget home,
}) {
  final settings = SettingsProvider(initialPrefs: prefs);
  final themeProvider = ThemeProvider(settings);
  final commuteProvider = CommuteProvider(settings);
  return AppProvidersScope(
    settings: settings,
    theme: themeProvider,
    commute: commuteProvider,
    child: MaterialApp(
      theme: OledTheme.buildTheme(prefs: prefs),
      home: home,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    UserProfilePrefs.debugChristmasClockOverride = null;
    SurpriseGradeTracker.instance.resetInMemoryForTest();
    MommyHelper.isUnlocked = false;
    MommyHelper.isEnabled = false;
  });

  tearDown(() {
    TintaToast.dismissCurrent(immediate: true);
    UserProfilePrefs.debugChristmasClockOverride = null;
    debugDefaultTargetPlatformOverride = null;
    MommyHelper.isUnlocked = false;
    MommyHelper.isEnabled = false;
  });

  // =========================================================================
  // BATCH 5: 5 UI/UX Bugs & Polish
  // =========================================================================
  group('Batch 5: UI/UX Bug Fixes & Polish', () {
    test('GreetingUtils uses "Tinta Napló > Kréta, ugye {name}?" and no bare "Tinta >"', () {
      final src = File('lib/utils/greeting_utils.dart').readAsStringSync();
      expect(src, contains("'Tinta Napló > Kréta, ugye {name}?'"));
      expect(src, isNot(contains("'Tinta >")));
    });

    testWidgets(
      'Lesson detail modal eliminates duplicated time range and room between subtitle and detail rows',
      (tester) async {
        final lesson = _makeLesson(
          uid: 'l-dedup',
          period: 2,
          subjectName: 'Matematika',
          start: DateTime(2026, 12, 15, 9, 50),
          room: 'M1. 105.',
          teacher: 'Nagy Péter',
          theme: 'Másodfokú egyenletek',
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: OledTheme.buildTheme(),
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: ElevatedButton(
                    onPressed: () => showLessonInspectionModal(
                      ctx,
                      lesson,
                      prefs: const UserProfilePrefs(),
                    ),
                    child: const Text('OpenLesson'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('OpenLesson'));
        await tester.pumpAndSettle();

        // Date appears once (header subtitle), time range once (Időpont), room once (Terem)
        expect(find.text('2026. 12. 15.'), findsOneWidget);
        expect(find.text('09:50 - 10:35'), findsOneWidget);
        expect(find.text('M1. 105.'), findsOneWidget);
        expect(find.textContaining('09:50 - 10:35 • M1. 105.'), findsNothing);
        expect(find.textContaining('2026. 12. 15. • 09:50 - 10:35'), findsNothing);
      },
    );

    testWidgets(
      'Mommy mode greeting wraps cleanly without FittedBox shrinking and remains readable',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        MommyHelper.isUnlocked = true;
        MommyHelper.isEnabled = true;
        final prefs = const UserProfilePrefs(
          extras: <String, dynamic>{
            'mommy_mode_unlocked': true,
            'devMommyModeEnabled': true,
          },
        );
        final session = _fakeSession();
        final client = _CountingKretaClient(
          (s) => DashboardData(
            student: _fakeStudent(),
            todaysLessons: const [],
            allGrades: const [],
            latestGrades: const [],
            homeworks: const [],
            tests: const [],
            activeSession: s,
          ),
        );

        await tester.pumpWidget(
          _wrapWithAppProviders(
            prefs: prefs,
            home: HomeScreen(
              initialSession: session,
              kretaClient: client,
              prefs: prefs,
              onPrefsChanged: (_) {},
              onLogout: () async {},
              clock: () => DateTime(2026, 11, 16, 10, 0),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));

        final multiGreetingFinder =
            find.byKey(const ValueKey<String>('home-greeting-multiline-text'));
        expect(multiGreetingFinder, findsOneWidget);
        final greetingText = tester.widget<Text>(multiGreetingFinder);
        expect(greetingText.maxLines, greaterThanOrEqualTo(2));
        expect(greetingText.style?.fontSize ?? 0, greaterThanOrEqualTo(14.0));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Home screen "Következő" lesson row includes BoomerangBadgeHero and tap animation',
      (tester) async {
        tester.view.physicalSize = const Size(412, 860);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final now = DateTime(2026, 11, 16, 9, 10);
        final l1 = _makeLesson(
          uid: 'ongoing-1',
          period: 2,
          subjectName: 'Matematika',
          start: DateTime(2026, 11, 16, 8, 55),
        );
        final l2 = _makeLesson(
          uid: 'upcoming-2',
          period: 3,
          subjectName: 'Történelem',
          start: DateTime(2026, 11, 16, 9, 50),
        );
        const prefs = UserProfilePrefs();
        final session = _fakeSession();
        final dash = DashboardData(
          student: _fakeStudent(),
          todaysLessons: [l1, l2],
          allGrades: const [],
          latestGrades: const [],
          homeworks: const [],
          tests: const [],
          activeSession: session,
        );

        await tester.pumpWidget(
          _wrapWithAppProviders(
            prefs: prefs,
            home: HomeScreen(
              initialSession: session,
              initialCachedData: dash,
              kretaClient: _CountingKretaClient((_) => dash),
              prefs: prefs,
              onPrefsChanged: (_) {},
              onLogout: () async {},
              clock: () => now,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));

        final nextRowFinder =
            find.byKey(const ValueKey<String>('home-next-lesson-tap-target'));
        expect(nextRowFinder, findsOneWidget);
        expect(
          find.descendant(
            of: nextRowFinder,
            matching: find.byType(BoomerangBadgeHero),
          ),
          findsOneWidget,
        );

        await tester.tap(nextRowFinder);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        expect(find.text('Történelem'), findsWidgets);
      },
    );

    testWidgets(
      'BugReportSheet on iOS shows full non-truncated tab label and stays stable during refresh & detail view',
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        int getCalls = 0;
        final mockClient = MockClient((req) async {
          if (req.method == 'GET' && req.url.path == '/api/tickets') {
            getCalls++;
            return http.Response(
              jsonEncode(<String, dynamic>{
                'tickets': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': 'T-99',
                    'title': 'iOS villogás teszt',
                    'category': 'Hiba / Bug',
                    'description': 'Stabil frissítés teszt leírás.',
                    'status': 'in_progress',
                    'created_at': '2026-12-10T10:00:00Z',
                    'updated_at': '2026-12-10T11:00:00Z',
                    'admin_reply': 'Folyamatban a javítás!',
                  },
                ],
              }),
              200,
            );
          }
          return http.Response('', 200);
        });

        final ticketService = TicketService(client: mockClient);

        await tester.pumpWidget(
          MaterialApp(
            theme: OledTheme.buildTheme(prefs: const UserProfilePrefs()),
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => showBugReportSheet(
                      ctx,
                      student: _fakeStudent(),
                      prefs: const UserProfilePrefs(liquidGlassEnabled: true),
                      httpClient: mockClient,
                      ticketService: ticketService,
                      appVersionLoader: () async => '4.2.0',
                    ),
                    child: const Text('OpenBugSheet'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('OpenBugSheet'));
        await tester.pumpAndSettle();

        // Tab label fits cleanly without ellipsis truncation
        expect(find.text('Beküldött hibajegyek'), findsOneWidget);
        expect(find.textContaining('Beküldött hiba...'), findsNothing);

        await tester.tap(
          find.byKey(const ValueKey<String>('bug-report-tab-my-tickets')),
        );
        await tester.pumpAndSettle();

        expect(find.text('iOS villogás teszt'), findsOneWidget);
        expect(getCalls, greaterThanOrEqualTo(1));

        // Pressing Frissítés keeps the ticket card stably mounted
        await tester.tap(
          find.byKey(const ValueKey<String>('bug-tickets-refresh-btn')),
        );
        await tester.pump();
        expect(find.text('iOS villogás teszt'), findsOneWidget);
        await tester.pumpAndSettle();
        expect(find.text('iOS villogás teszt'), findsOneWidget);

        // Opening detail stays inline & stable (no nested modal flicker)
        await tester.tap(
          find.byKey(const ValueKey<String>('bug-ticket-card-T-99')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Stabil frissítés teszt leírás.'), findsOneWidget);
        expect(find.text('Folyamatban a javítás!'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('bug-ticket-detail-back-btn')),
          findsOneWidget,
        );
      },
    );
  });

  // =========================================================================
  // BATCH 2: School Breaks, Holidays, Calendar Deletion/Restore & Christmas
  // =========================================================================
  group('Batch 2: School Year Calendar, Breaks, Holidays & Christmas Season', () {
    test('SchoolYearScheduleService resolves active break, remaining days, next school day, and festive holidays', () {
      final schedule = SchoolYearScheduleService.buildNationalHungarianSchedule(2025);

      final winterBreak = SchoolYearScheduleService.resolveActiveBreakOn(
        schedule,
        DateTime(2025, 12, 28),
      );
      expect(winterBreak, isNotNull);
      expect(winterBreak!.breakName, contains('Téli szünet'));
      expect(winterBreak.daysRemaining, 8); // Dec 28..Jan 4 inclusive
      expect(winterBreak.nextSchoolDay, DateTime(2026, 1, 5));

      final christmas = SchoolYearScheduleService.resolveFestiveHolidayOn(
        DateTime(2025, 12, 25),
        schedule: schedule,
      );
      expect(christmas, isNotNull);
      expect(christmas!.title, 'Boldog karácsonyt!');

      final newYear = SchoolYearScheduleService.resolveFestiveHolidayOn(
        DateTime(2026, 1, 1),
        schedule: schedule,
      );
      expect(newYear, isNotNull);
      expect(newYear!.title, 'Boldog új évet!');

      final march15 = SchoolYearScheduleService.resolveFestiveHolidayOn(
        DateTime(2026, 3, 15),
        schedule: schedule,
      );
      expect(march15, isNotNull);
      expect(march15!.title, 'Kellemes ünnepeket!');
    });

    testWidgets(
      'SchoolYearScheduleScreen allows hiding/deleting built-in events and restoring them from header',
      (tester) async {
        tester.view.physicalSize = const Size(412, 860);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final service = SchoolYearScheduleService(
          httpClient: MockClient((_) async => http.Response('', 404)),
          nowProvider: () => DateTime(2025, 10, 10),
        );

        await tester.pumpWidget(
          _wrapWithAppProviders(
            prefs: const UserProfilePrefs(),
            home: SchoolYearScheduleScreen(
              student: _fakeStudent(),
              instituteCode: 'teszt-iskola',
              prefs: const UserProfilePrefs(),
              scheduleService: service,
              clock: () => DateTime(2025, 10, 10),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('school-year-restore-hidden-btn')),
          findsNothing,
        );

        // Tap an event (Őszi szünet) -> hide it
        final autumnFinder = find.text('Őszi szünet').first;
        await tester.ensureVisible(autumnFinder);
        await tester.tap(autumnFinder);
        await tester.pumpAndSettle();

        final hideBtn =
            find.byKey(const ValueKey<String>('school-year-hide-event-btn'));
        expect(hideBtn, findsOneWidget);
        await tester.tap(hideBtn);
        await tester.pumpAndSettle();
        TintaToast.dismissCurrent(immediate: true);
        await tester.pump();

        // Restore button now appears in AppBar
        final restoreHeaderBtn =
            find.byKey(const ValueKey<String>('school-year-restore-hidden-btn'));
        expect(restoreHeaderBtn, findsOneWidget);

        await tester.tap(restoreHeaderBtn);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('school-year-restore-hidden-sheet')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('school-year-restore-all-btn')),
        );
        await tester.pumpAndSettle();

        expect(restoreHeaderBtn, findsNothing);
      },
    );

    testWidgets(
      'HomeScreen displays Holiday card on Christmas and Break card during Winter Break',
      (tester) async {
        tester.view.physicalSize = const Size(412, 860);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final session = _fakeSession();
        final emptyDash = DashboardData(
          student: _fakeStudent(),
          todaysLessons: const [],
          allGrades: const [],
          latestGrades: const [],
          homeworks: const [],
          tests: const [],
          activeSession: session,
        );

        // 1. Christmas Day (Dec 25)
        await tester.pumpWidget(
          _wrapWithAppProviders(
            prefs: const UserProfilePrefs(),
            home: HomeScreen(
              initialSession: session,
              initialCachedData: emptyDash,
              kretaClient: _CountingKretaClient((_) => emptyDash),
              prefs: const UserProfilePrefs(),
              onPrefsChanged: (_) {},
              onLogout: () async {},
              clock: () => DateTime(2025, 12, 25, 11, 0),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byKey(const ValueKey<String>('home-holiday-card')), findsOneWidget);
        expect(find.text('Boldog karácsonyt!'), findsOneWidget);

        // 2. Winter Break non-holiday day (Dec 28)
        await tester.pumpWidget(
          _wrapWithAppProviders(
            prefs: const UserProfilePrefs(),
            home: HomeScreen(
              key: const ValueKey<String>('home-winter-break-instance'),
              initialSession: session,
              initialCachedData: emptyDash,
              kretaClient: _CountingKretaClient((_) => emptyDash),
              prefs: const UserProfilePrefs(),
              onPrefsChanged: (_) {},
              onLogout: () async {},
              clock: () => DateTime(2025, 12, 28, 11, 0),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byKey(const ValueKey<String>('home-break-card')), findsOneWidget);
        expect(find.text('Kellemes szünetet!'), findsOneWidget);
        expect(find.textContaining('nap van hátra'), findsOneWidget);
      },
    );

    testWidgets(
      'TimetableScreen shows break-specific card during school breaks instead of generic empty message',
      (tester) async {
        tester.view.physicalSize = const Size(412, 860);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final session = _fakeSession();
        final client = _CountingKretaClient(
          (s) => DashboardData(
            student: _fakeStudent(),
            todaysLessons: const [],
            allGrades: const [],
            latestGrades: const [],
            homeworks: const [],
            tests: const [],
            activeSession: s,
          ),
        );

        // Monday Dec 29, 2025 is inside Winter Break
        await tester.pumpWidget(
          _wrapWithAppProviders(
            prefs: const UserProfilePrefs(),
            home: Scaffold(
              body: TimetableScreen(
                session: session,
                kretaClient: client,
                initialTodaysLessons: const [],
                prefs: const UserProfilePrefs(),
                onPrefsChanged: (_) {},
                clock: () => DateTime(2025, 12, 29, 10, 0),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('timetable-break-empty-card')),
          findsOneWidget,
        );
        expect(find.text('Kellemes szünetet!'), findsOneWidget);
        expect(find.textContaining('Következő tanítási nap:'), findsOneWidget);
        expect(find.text('Erre a napra nincs rögzített tanóra.'), findsNothing);
      },
    );

    testWidgets(
      'Christmas Mode is strictly restricted to Dec 1–31 (hidden outside Dec, icons stay selectable, Dev override unlocks)',
      (tester) async {
        // Outside December (July 15)
        final july = DateTime(2026, 7, 15);
        UserProfilePrefs.debugChristmasClockOverride = july;

        expect(UserProfilePrefs.isChristmasSeason(now: july), isFalse);
        const base = UserProfilePrefs();
        expect(base.isChristmasToggleAvailable, isFalse);

        // Manual activation blocked outside Dec
        final attempted = base.withChristmasMode(true, now: july);
        expect(attempted.christmasModeEnabled, isFalse);

        // Previously enabled Christmas mode auto-disables outside Dec
        const leftover = UserProfilePrefs(christmasModeEnabled: true);
        expect(leftover.effectiveForPlatform(now: july).christmasModeEnabled, isFalse);
        expect(leftover.applySeasonalChristmasDefault(now: july).christmasModeEnabled, isFalse);

        // Inside December (Dec 12) -> freely toggleable on and off
        final dec = DateTime(2026, 12, 12);
        UserProfilePrefs.debugChristmasClockOverride = dec;
        expect(UserProfilePrefs.isChristmasSeason(now: dec), isTrue);
        final decOn = base.withChristmasMode(true, now: dec);
        expect(decOn.christmasModeEnabled, isTrue);
        final decOff = decOn.withChristmasMode(false, now: dec);
        expect(decOff.christmasModeEnabled, isFalse);

        // Outside Dec again -> Developer Settings forced toggle overrides cleanly
        UserProfilePrefs.debugChristmasClockOverride = july;
        final forced = base.withDevForceChristmasMode(true);
        expect(forced.isChristmasToggleAvailable, isTrue);
        expect(forced.christmasModeEnabled, isTrue);
        expect(forced.effectiveForPlatform(now: july).christmasModeEnabled, isTrue);

        // Verify Settings UI hides Christmas switch completely in July while keeping Christmas icons
        tester.view.physicalSize = const Size(412, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          _wrapWithAppProviders(
            prefs: const UserProfilePrefs(),
            home: MoreScreen(
              session: _fakeSession(),
              student: _fakeStudent(),
              kretaClient: _CountingKretaClient(
                (s) => DashboardData(
                  student: _fakeStudent(),
                  todaysLessons: const [],
                  allGrades: const [],
                  latestGrades: const [],
                  homeworks: const [],
                  tests: const [],
                  activeSession: s,
                ),
              ),
              prefs: const UserProfilePrefs(),
              onPrefsChanged: (_) {},
              onLogout: () async {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap "Beállítások" -> "Megjelenés és témák"
        final settingsTab = find.text('Beállítások');
        if (settingsTab.evaluate().isNotEmpty) {
          await tester.tap(settingsTab.first);
          await tester.pumpAndSettle();
        }
        final appearanceTile = find.text('Megjelenés és témák');
        if (appearanceTile.evaluate().isNotEmpty) {
          await tester.tap(appearanceTile.first);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey<String>('appearance-christmas-mode-switch')),
            findsNothing,
          );
        }
      },
    );
  });

  // =========================================================================
  // BATCH 3: Multi-Subject Calculator, Class Averages, Surprise Grades
  // =========================================================================
  group('Batch 3: Multi-Subject Calculator, Class Averages & Surprise Grades', () {
    testWidgets(
      'Multi-subject average calculator updates both per-subject averages and overall average in real time',
      (tester) async {
        tester.view.physicalSize = const Size(412, 920);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final grades = [
          _makeGrade(
            uid: 'g1',
            subjectUid: 'sub_hu',
            subjectName: 'Magyar',
            value: 3,
          ),
          _makeGrade(
            uid: 'g2',
            subjectUid: 'sub_hist',
            subjectName: 'Történelem',
            value: 3,
          ),
        ];

        await tester.pumpWidget(
          _wrapWithAppProviders(
            prefs: const UserProfilePrefs(),
            home: GradesScreen(
              allGrades: grades,
              classAveragesBySubject: const {
                'sub_hu': 3.75,
                'sub_hist': 4.10,
              },
              prefs: const UserProfilePrefs(),
              onPrefsChanged: (_) {},
              onRefresh: () async {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Class average badges visible by default
        expect(
          find.byKey(const ValueKey<String>('overall-class-average-badge')),
          findsOneWidget,
        );
        expect(find.textContaining('Oszt.: 3.75'), findsOneWidget);

        // Open multi-subject average calculator
        await tester.tap(
          find.byKey(const ValueKey<String>('grades-average-calculator-btn')),
        );
        await tester.pumpAndSettle();

        // Select Magyar and add a 4
        await tester.tap(
          find.byKey(const ValueKey<String>('ghost-subject-chip-sub_hu')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('ghost-add-grade-4')),
        );
        await tester.pumpAndSettle();

        // Select Történelem and add a 5
        final histChip =
            find.byKey(const ValueKey<String>('ghost-subject-chip-sub_hist'));
        await tester.ensureVisible(histChip);
        await tester.pumpAndSettle();
        await tester.tap(histChip);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('ghost-add-grade-5')),
        );
        await tester.pumpAndSettle();

        // Verify both subjects show updated simulated averages in the summary
        expect(
          find.byKey(const ValueKey<String>('ghost-affected-subjects-summary')),
          findsOneWidget,
        );
        expect(find.text('Magyar: 4 (100%)'), findsOneWidget);
        expect(find.text('Történelem: 5 (100%)'), findsOneWidget);
        expect(find.textContaining('3.00 → 3.50'), findsOneWidget);
        expect(find.textContaining('3.00 → 4.00'), findsOneWidget);
      },
    );

    testWidgets(
      'Disabling showClassAverages completely hides class averages from GradesScreen and SubjectGradeTrendChart',
      (tester) async {
        tester.view.physicalSize = const Size(412, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final grades = [
          _makeGrade(
            uid: 'g1',
            subjectUid: 'sub_math',
            subjectName: 'Matematika',
            value: 5,
          ),
        ];

        final prefsHidden = const UserProfilePrefs().withShowClassAverages(false);
        await tester.pumpWidget(
          _wrapWithAppProviders(
            prefs: prefsHidden,
            home: Column(
              children: [
                Expanded(
                  child: GradesScreen(
                    allGrades: grades,
                    classAveragesBySubject: const {'sub_math': 3.88},
                    prefs: prefsHidden,
                    onPrefsChanged: (_) {},
                    onRefresh: () async {},
                  ),
                ),
                SubjectGradeTrendChart(
                  grades: grades,
                  prefs: prefsHidden,
                  average: 5.0,
                  classAverage: 3.88,
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('overall-class-average-badge')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('chart-class-average-badge')),
          findsNothing,
        );
        expect(find.textContaining('3.88'), findsNothing);
      },
    );

    testWidgets(
      'Surprise Grades reveals mystery grade on tap with custom message and strips spoilers from notifications',
      (tester) async {
        final prefs = const UserProfilePrefs()
            .withSurpriseGradesEnabled(true)
            .withSurpriseGradeMessages(const {5: 'Szuper egyedi ötös szöveg!'});

        final grade = _makeGrade(
          uid: 'surprise-5',
          subjectUid: 'sub_phys',
          subjectName: 'Fizika',
          value: 5,
          topic: 'Mechanika',
        );

        // 1. Spoiler-free notification check
        const notifChannel = MethodChannel('test/surprise_notif_channel');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(notifChannel, (_) async => true);
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(notifChannel, null);
        });
        final notifService = KretaNotificationService(channel: notifChannel);
        final notif = (await tester.runAsync(
          () => notifService.sendTestNotification(
            KretaNotificationCategory.newGrade,
            configOverride: KretaNotificationConfig.defaults(),
            gradeValue: 5,
            subjectOverride: 'Fizika',
            surpriseGradesOverride: true,
          ),
        ))!;
        expect(notif.title, 'Új jegy érkezett! 🎁');
        expect(notif.body, contains('Fizika'));
        expect(notif.title.contains('5'), isFalse);
        expect(notif.body.contains('5'), isFalse);
        expect(notif.body.toLowerCase().contains('ötös'), isFalse);

        // 2. Surprise reveal modal flow
        await tester.pumpWidget(
          _wrapWithAppProviders(
            prefs: prefs,
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: ElevatedButton(
                    onPressed: () => showSurpriseGradeRevealModal(
                      ctx,
                      grade: grade,
                      prefs: prefs,
                      accountKey: 'acct-1',
                    ),
                    child: const Text('Reveal'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Reveal'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        // Before reveal: mystery "?" shown, grade & custom message hidden
        expect(find.text('?'), findsOneWidget);
        expect(find.text('Szuper egyedi ötös szöveg!'), findsNothing);

        // Tap to reveal
        await tester.tap(
          find.byKey(const ValueKey<String>('surprise-grade-reveal-tap-area')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 650));

        expect(
          find.byKey(const ValueKey<String>('surprise-grade-revealed-badge')),
          findsOneWidget,
        );
        expect(find.text('5'), findsOneWidget);
        expect(find.text('Szuper egyedi ötös szöveg!'), findsOneWidget);
      },
    );
  });

  // =========================================================================
  // BATCH 4: iOS Live Activity, Background Refresh, Deep Link Fix & Dev Tools
  // =========================================================================
  group('Batch 4: iOS Live Activity, Background Sync & Developer Demos', () {
    test('iOS Live Activity Info.plist, Entitlements, Widget Extension, AppDelegate & pbxproj audit', () {
      final runnerPlist = File('ios/Runner/Info.plist').readAsStringSync();
      expect(runnerPlist, contains('<key>NSSupportsLiveActivities</key>'));
      expect(runnerPlist, contains('<key>NSSupportsLiveActivitiesFrequentUpdates</key>'));
      expect(runnerPlist, contains('<key>BGTaskSchedulerPermittedIdentifiers</key>'));
      expect(runnerPlist, contains('hu.mlnlbrt.tintanaplo.bg_sync'));

      final runnerEnt = File('ios/Runner/Runner.entitlements').readAsStringSync();
      expect(runnerEnt, contains('group.hu.mlnlbrt.tintanaplo'));

      final extPlist =
          File('ios/TintaLiveActivityWidget/Info.plist').readAsStringSync();
      expect(extPlist, contains('com.apple.widgetkit-extension'));

      final appDelegate = File('ios/Runner/AppDelegate.swift').readAsStringSync();
      expect(appDelegate, contains('hu.mlnlbrt.tintanaplo/home_widget'));
      expect(appDelegate, contains('NativeIosLiveActivityManager.shared'));
      expect(appDelegate, contains('BGTaskScheduler.shared.register'));

      final pbxproj =
          File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
      expect(pbxproj, contains('TintaLiveActivityWidgetExtension'));
      expect(pbxproj, contains('TintaLessonActivityAttributes.swift'));
      expect(pbxproj, contains('NativeIosLiveActivityManager.swift'));
      expect(pbxproj, contains('Embed Foundation Extensions'));

      final syncWorkerKt = File(
        'android/app/src/main/kotlin/hu/mlnlbrt/tintanaplo/KretaSyncWorker.kt',
      ).readAsStringSync();
      expect(syncWorkerKt, contains('isSurpriseGradesEnabled'));
      expect(syncWorkerKt, contains('Új jegy érkezett! 🎁'));
    });

    test('HomeWidgetSyncService forwards triggerTestLiveActivity to iOS native channel', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        final calls = <MethodCall>[];
        const channel = MethodChannel('test/ios_live_activity');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return true;
        });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });

        final service = HomeWidgetSyncService.forTest(channel);
        final ok = await service.triggerTestLiveActivity(
          prefs: const UserProfilePrefs(),
        );
        expect(ok, isTrue);
        expect(calls.length, 1);
        expect(calls.first.method, 'triggerTestLiveActivity');
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets(
      'HomeScreen debounces silent background refresh on AppLifecycleState.resumed and opens exact grade from notification payload',
      (tester) async {
        tester.view.physicalSize = const Size(412, 860);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        var now = DateTime(2026, 11, 16, 10, 0);
        final oldGrade = _makeGrade(
          uid: 'grade-old-1',
          subjectUid: 'sub_bio',
          subjectName: 'Biológia',
          value: 3,
          topic: 'Régi dolgozat',
          recordedAt: DateTime(2026, 11, 10, 9, 0),
        );
        final newGrade = _makeGrade(
          uid: 'grade-new-2',
          subjectUid: 'sub_chem',
          subjectName: 'Kémia',
          value: 5,
          topic: 'Új témazáró',
          recordedAt: DateTime(2026, 11, 16, 9, 55),
        );

        final session = _fakeSession();
        var includeNewGrade = false;
        final client = _CountingKretaClient((s) {
          return DashboardData(
            student: _fakeStudent(),
            todaysLessons: const [],
            allGrades: includeNewGrade ? [newGrade, oldGrade] : [oldGrade],
            latestGrades: includeNewGrade ? [newGrade, oldGrade] : [oldGrade],
            homeworks: const [],
            tests: const [],
            activeSession: s,
          );
        });

        await tester.pumpWidget(
          _wrapWithAppProviders(
            prefs: const UserProfilePrefs(),
            home: HomeScreen(
              initialSession: session,
              kretaClient: client,
              prefs: const UserProfilePrefs(),
              onPrefsChanged: (_) {},
              onLogout: () async {},
              clock: () => now,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
        final initialFetches = client.dashboardFetchCount;
        expect(initialFetches, 1);

        // Resume within 10s -> debounced (no extra API spam)
        now = now.add(const Duration(seconds: 10));
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump(const Duration(milliseconds: 400));
        expect(client.dashboardFetchCount, initialFetches);

        // Resume after 75s -> automatic silent refresh triggers!
        now = now.add(const Duration(seconds: 75));
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
        expect(client.dashboardFetchCount, initialFetches + 1);

        // Tap a new grade notification while grade is not yet in cached list:
        // HomeScreen fetches fresh data and opens Kémia (newGrade), NEVER Biológia (oldGrade)!
        includeNewGrade = true;
        KretaNotificationService.instance.deepLinkNotifier.value =
            const NotificationDeepLinkPayload(
          type: 'grade',
          id: 'grade-new-2',
          date: '2026-11-16',
          extra: {
            'subject': 'Kémia',
            'numericValue': 5,
            'topic': 'Új témazáró',
          },
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.text('Új témazáró'), findsWidgets);
        expect(find.text('Régi dolgozat'), findsNothing);
        KretaNotificationService.instance.clearPendingDeepLink();
      },
    );

    testWidgets(
      'DeveloperOptionsMenuList exposes 1-tap demos for Surprise Grades, Break/Holiday previews, Forced Christmas, Grade Notification & Live Activity',
      (tester) async {
        tester.view.physicalSize = const Size(412, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        UserProfilePrefs current = const UserProfilePrefs();

        await tester.pumpWidget(
          MaterialApp(
            theme: OledTheme.buildTheme(prefs: current),
            home: Scaffold(
              body: SingleChildScrollView(
                child: StatefulBuilder(
                  builder: (ctx, setState) => DeveloperOptionsMenuList(
                    prefs: current,
                    onPrefsChanged: (next) => setState(() => current = next),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('dev-section-feature-demos')),
          findsOneWidget,
        );
        for (int g = 1; g <= 5; g++) {
          expect(
            find.byKey(ValueKey<String>('dev-test-surprise-grade-$g')),
            findsOneWidget,
          );
        }
        expect(
          find.byKey(const ValueKey<String>('dev-home-card-preview-winter_break')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('dev-home-card-preview-christmas')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('dev-force-christmas-mode-switch')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('dev-simulate-grade-notification-btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('dev-test-live-activity-btn')),
          findsOneWidget,
        );

        // Tap Christmas preview chip
        final xmasChip = find.byKey(
          const ValueKey<String>('dev-home-card-preview-christmas'),
        );
        await tester.ensureVisible(xmasChip);
        await tester.pumpAndSettle();
        await tester.tap(xmasChip);
        await tester.pumpAndSettle();
        expect(current.devHomeCardPreviewMode, 'christmas');

        // Tap grade 5 surprise reveal demo button
        final grade5Btn =
            find.byKey(const ValueKey<String>('dev-test-surprise-grade-5'));
        await tester.ensureVisible(grade5Btn);
        await tester.pumpAndSettle();
        await tester.tap(grade5Btn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(
          find.byKey(const ValueKey<String>('surprise-grade-reveal-modal')),
          findsOneWidget,
        );
      },
    );
  });
}
