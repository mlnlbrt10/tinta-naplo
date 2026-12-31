import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tinta_naplo/screens/home_screen.dart';
import 'package:tinta_naplo/screens/timetable_screen.dart';
import 'package:tinta_naplo/services/demo_data_service.dart';
import 'package:tinta_naplo/services/kreta_client.dart';
import 'package:tinta_naplo/services/school_year_schedule_service.dart';
import 'package:tinta_naplo/services/token_storage_service.dart';
import 'package:tinta_naplo/theme/oled_theme.dart';
import 'package:tinta_naplo/widgets/animation_helpers.dart';
import 'package:tinta_naplo/widgets/christmas_snowfall_overlay.dart';
import 'package:tinta_naplo/widgets/frosted_inspection_modal.dart';
import 'package:tinta_naplo/widgets/new_year_fireworks_overlay.dart';
import 'package:tinta_naplo/widgets/period_countdown_badge.dart';
import 'package:tinta_naplo/widgets/subject_icon.dart';
import 'package:tinta_naplo/widgets/tinta_liquid_glass.dart';

class _StubKretaClient extends KretaClient {
  final DashboardData Function(StoredSession) builder;
  final List<Lesson> Function(DateTime from, DateTime to)? lessonsBuilder;

  _StubKretaClient(this.builder, {this.lessonsBuilder});

  @override
  Future<DashboardData?> loadCachedDashboard(StoredSession session) async =>
      builder(session);

  @override
  Future<DashboardData> fetchDashboardData(StoredSession session) async =>
      builder(session);

  @override
  Future<List<Lesson>> fetchTimetableForRange(
    StoredSession session, {
    required DateTime from,
    required DateTime to,
  }) async {
    if (lessonsBuilder != null) return lessonsBuilder!(from, to);
    return const <Lesson>[];
  }

  @override
  Future<List<Test>> fetchTestsForRange(
    StoredSession session, {
    required DateTime from,
    required DateTime to,
  }) async =>
      const <Test>[];
}

StoredSession _session() => StoredSession(
      accessToken: 'tok',
      refreshToken: 'ref',
      idToken: 'id',
      instituteCode: 'teszt',
      userName: 'teszt',
      expiresAt: DateTime(2030, 1, 1),
    );

DashboardData _emptyDash(
  StoredSession session, {
  List<Omission> omissions = const <Omission>[],
  List<Lesson> lessons = const <Lesson>[],
}) =>
    DashboardData(
      student: DemoDataService.instance.buildDemoStudent(),
      todaysLessons: lessons,
      allGrades: const <Grade>[],
      latestGrades: const <Grade>[],
      homeworks: const <Homework>[],
      tests: const <Test>[],
      omissions: omissions,
      activeSession: session,
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    appRouteObserver.resetForTesting();
    TintaLiquidGlassManager.setAppForeground(true);
    TintaLiquidGlassManager.setPredictiveBackActive(false);
    TintaLiquidGlassManager.setRouteModalActive(false);
  });

  tearDown(() {
    NewYearFireworksOverlay.autoSeasonEnabled = false;
  });

  testWidgets(
    '1a. Fireworks render strictly on Home tab in background, not on other tabs or ChristmasAndBackgroundOverlay',
    (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final session = _session();
      final dash = _emptyDash(session);
      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: <NavigatorObserver>[appRouteObserver],
          theme: OledTheme.buildTheme(prefs: const UserProfilePrefs()),
          home: HomeScreen(
            initialSession: session,
            initialCachedData: dash,
            kretaClient: _StubKretaClient((_) => dash),
            prefs: const UserProfilePrefs().withExtra(
              'devHomeCardPreviewMode',
              'new_year',
            ),
            onPrefsChanged: (_) {},
            onLogout: () async {},
            clock: () => DateTime(2026, 12, 31, 22, 0),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        find.byKey(const ValueKey<String>('new-year-fireworks-overlay')),
        findsOneWidget,
      );

      // Verify fireworks live behind the Scaffold in the stack.
      final overlayFinder = find.byKey(
        const ValueKey<String>('new-year-fireworks-overlay'),
      );
      final overlayWidget = tester.widget<IgnorePointer>(overlayFinder);
      expect(overlayWidget.child, isA<RepaintBoundary>());

      // Switching away from Home tab (to Grades tab) removes fireworks.
      await tester.tap(find.text('Jegyek').last);
      await tester.pump(const Duration(milliseconds: 350));
      expect(overlayFinder, findsNothing);

      // ChristmasAndBackgroundOverlay by itself (used in Settings / other screens)
      // must NOT render fireworks even during New Year season.
      NewYearFireworksOverlay.autoSeasonEnabled = true;
      await tester.pumpWidget(
        MaterialApp(
          theme: OledTheme.buildTheme(prefs: const UserProfilePrefs()),
          home: ChristmasAndBackgroundOverlay(
            prefs: const UserProfilePrefs().withExtra(
              'devHomeCardPreviewMode',
              'new_year',
            ),
            child: const Scaffold(body: Text('Settings')),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.byKey(const ValueKey<String>('new-year-fireworks-overlay')),
        findsNothing,
      );
    },
  );

  testWidgets(
    '1b. Fireworks resume cleanly after opening modal and pushing/popping Settings route',
    (tester) async {
      final paused = ValueNotifier<bool>(false);
      final resumeEpoch = ValueNotifier<int>(0);
      addTearDown(() {
        paused.dispose();
        resumeEpoch.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: <NavigatorObserver>[appRouteObserver],
          home: Builder(
            builder: (context) => Scaffold(
              body: NewYearFireworksOverlay(
                enabled: true,
                pausedListenable: paused,
                resumeEpochListenable: resumeEpoch,
                child: Center(
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.of(context).push(
                        SmoothSharedAxisRoute<void>(
                          page: Scaffold(
                            appBar: AppBar(title: const Text('Settings')),
                            body: const Text('Settings Body'),
                          ),
                        ),
                      );
                    },
                    child: const Text('Open Settings'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      // Advance past launch into explosion phase without errors.
      for (int i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Push opaque Settings route (simulates Home -> Settings navigation).
      paused.value = true;
      await tester.tap(find.text('Open Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Settings Body'), findsOneWidget);

      // Pop back and resume.
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      nav.pop();
      paused.value = false;
      resumeEpoch.value++;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // Verify ticker is still actively ticking by pumping additional frames
      // and confirming zero exceptions + active fireworks widget.
      expect(
        find.byKey(const ValueKey<String>('new-year-fireworks-overlay')),
        findsOneWidget,
      );
      expect(tester.binding.hasScheduledFrame, isTrue);
      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 32));
      }
      expect(tester.binding.hasScheduledFrame, isTrue);
    },
  );

  testWidgets(
    '2. LiquidBubbleTabBar anchors outer wall and squishes opposite side inward, then springs back',
    (tester) async {
      int selected = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => Center(
                child: SizedBox(
                  width: 340,
                  child: LiquidBubbleTabBar(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    selectedIndex: selected,
                    onSelected: (idx) => setState(() => selected = idx),
                    items: const [
                      LiquidBubbleTabItem(label: 'Első'),
                      LiquidBubbleTabItem(label: 'Második'),
                      LiquidBubbleTabItem(label: 'Harmadik'),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final barFinder = find.byType(LiquidBubbleTabBar);
      final pillFinder = find.descendant(
        of: barFinder,
        matching:
            find.byWidgetPredicate((w) => w is Positioned && w.width != null),
      );
      final transformFinder = find.descendant(
        of: pillFinder,
        matching: find.byType(Transform),
      );
      final trackSize = tester.getSize(
        find.descendant(of: barFinder, matching: find.byType(LayoutBuilder)).first,
      );

      // Push hard into the left boundary.
      final g = await tester.startGesture(tester.getCenter(find.text('Első')));
      await tester.pump(const Duration(milliseconds: 110));
      await g.moveBy(const Offset(-160, 0));
      for (int i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      var pill = tester.widget<Positioned>(pillFinder);
      var transform = tester.widget<Transform>(transformFinder.first);
      expect(pill.left!, closeTo(0.0, 0.01));
      expect(transform.alignment, Alignment.centerLeft);
      expect(transform.transform.storage[0], lessThan(0.88));

      // Push hard into the right boundary.
      await g.moveBy(const Offset(520, 0));
      for (int i = 0; i < 16; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      pill = tester.widget<Positioned>(pillFinder);
      transform = tester.widget<Transform>(transformFinder.first);
      expect(pill.left! + pill.width!, closeTo(trackSize.width, 0.05));
      expect(transform.alignment, Alignment.centerRight);
      expect(transform.transform.storage[0], lessThan(0.88));

      // Release and verify elastic spring-back returns cleanly to scaleX = 1.0.
      await g.up();
      await tester.pumpAndSettle();
      transform = tester.widget<Transform>(transformFinder.first);
      expect(transform.transform.storage[0], closeTo(1.0, 0.01));
    },
  );

  testWidgets(
    '3. Home holiday+break card shows remaining break days ONLY in separate badge',
    (tester) async {
      final session = _session();
      final dash = _emptyDash(session);
      await tester.pumpWidget(
        MaterialApp(
          theme: OledTheme.buildTheme(prefs: const UserProfilePrefs()),
          home: HomeScreen(
            initialSession: session,
            initialCachedData: dash,
            kretaClient: _StubKretaClient((_) => dash),
            prefs: const UserProfilePrefs(),
            onPrefsChanged: (_) {},
            onLogout: () async {},
            clock: () => DateTime(2025, 12, 25, 11, 0),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.byKey(const ValueKey<String>('home-holiday-card')),
        findsOneWidget,
      );
      // Remaining days must appear only ONCE (in the pill badge, not subtitle).
      expect(find.textContaining('nap van hátra'), findsNothing);
      expect(find.textContaining('nap hátra'), findsOneWidget);
    },
  );

  testWidgets(
    '4. Exam detail popup SVG icon container is strictly circular (BoxShape.circle)',
    (tester) async {
      final exam = Test(
        uid: 'exam-circle-1',
        date: DateTime(2026, 12, 10, 9, 0),
        reportDate: DateTime(2026, 12, 3),
        lessonNumber: 2,
        subjectName: 'Matematika',
        subject: Subject(
          uid: 's-math',
          name: 'Matematika',
          category: NameUidDesc.EMPTY,
          sortIndex: 0,
        ),
        teacherName: 'Kiss Béla',
        theme: 'Függvények',
        mode: NameUidDesc.EMPTY,
        method: NameUidDesc(uid: 'm', name: 'tz', description: 'Témazáró'),
        classGroup: UidObj(uid: 'cg-1'),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: OledTheme.buildTheme(prefs: const UserProfilePrefs()),
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showTestInspectionModal(
                  context,
                  exam,
                  prefs: const UserProfilePrefs(),
                ),
                child: const Text('Open Exam'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Exam'));
      await tester.pumpAndSettle();

      final badgeFinder = find.byKey(
        const ValueKey<String>('exam-modal-subject-badge'),
      );
      final badge = tester.widget<SubjectIconBadge>(badgeFinder);
      expect(badge.circular, isTrue);

      final container = tester.widget<Container>(
        find.descendant(of: badgeFinder, matching: find.byType(Container)),
      );
      final deco = container.decoration! as BoxDecoration;
      expect(deco.shape, BoxShape.circle);
      expect(deco.borderRadius, isNull);
    },
  );

  test('5. UI holiday subtitles have zero en/em dashes while parsers still handle them', () {
    for (final date in [
      DateTime(2027, 3, 15),
      DateTime(2027, 5, 1),
      DateTime(2027, 8, 20),
      DateTime(2026, 10, 23),
      DateTime(2026, 11, 1),
    ]) {
      final info = SchoolYearScheduleService.resolveFestiveHolidayOn(date);
      expect(info, isNotNull);
      expect(info!.subtitle, isNot(contains('\u2013')));
      expect(info.subtitle, isNot(contains('\u2014')));
    }

    // Input validators / HTML parsers must keep recognizing external em/en dashes.
    expect(isValidSubstituteTeacherName('\u2014'), isFalse);
    final parsed = SchoolYearScheduleService.parseSchoolYearHtml(
      '<p>Őszi szünet: 2026. október 24. \u2013 november 1.</p>',
      schoolYearStart: 2026,
    );
    expect(parsed, isNotEmpty);
  });

  testWidgets(
    '6. TimetableScreen does NOT render upcoming break banner on normal school days',
    (tester) async {
      tester.view.physicalSize = const Size(412, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final session = _session();
      // Monday Mar 22, 2027 is a normal school day just before Spring Break (Mar 25).
      final day = DateTime(2027, 3, 22);
      final lesson = Lesson(
        uid: 'l-1',
        name: 'Matematika',
        classNo: 1,
        start: DateTime(2027, 3, 22, 8, 0),
        end: DateTime(2027, 3, 22, 8, 45),
        date: day,
        teacher: 'Kiss Béla',
        subject: Subject(
          uid: 's-math',
          name: 'Matematika',
          category: NameUidDesc.EMPTY,
          sortIndex: 0,
        ),
        room: '101',
        group: UidObj(uid: 'cg-1'),
        state: NameUidDesc(uid: 'm', name: 'Megtartott', description: 'Megtartott'),
        type: NameUidDesc.EMPTY,
        deputyTeacher: null,
        presenceType: NameUidDesc.EMPTY,
        isCancelled: false,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: OledTheme.buildTheme(prefs: const UserProfilePrefs()),
          home: Scaffold(
            body: TimetableScreen(
              session: session,
              kretaClient: _StubKretaClient(
                (s) => _emptyDash(s, lessons: [lesson]),
                lessonsBuilder: (_, _) => [lesson],
              ),
              initialTodaysLessons: [lesson],
              prefs: const UserProfilePrefs(),
              onPrefsChanged: (_) {},
              clock: () => DateTime(2027, 3, 21, 18, 0),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));

      expect(
        find.byKey(const ValueKey<String>('timetable-upcoming-break-banner')),
        findsNothing,
      );
    },
  );

  testWidgets(
    '7. HomeScreen uses pre-hydrated unexcused banner state immediately on frame 1 (no pop-in jump)',
    (tester) async {
      final session = _session();
      final omission = Omission(
        uid: 'om-1',
        date: DateTime(2026, 12, 10),
        creatingTime: DateTime(2026, 12, 10, 12, 0),
        teacher: 'Kiss Béla',
        subject: Subject(
          uid: 's-math',
          name: 'Matematika',
          category: NameUidDesc.EMPTY,
          sortIndex: 0,
        ),
        mode: NameUidDesc.EMPTY,
        type: NameUidDesc(uid: 't', name: 'Hianyzas', description: 'Hiányzás'),
        justificationState: 'Igazolatlan',
        justificationType: NameUidDesc.EMPTY,
        delayTimeMinutes: 0,
      );
      final dash = _emptyDash(session, omissions: [omission]);

      await tester.pumpWidget(
        MaterialApp(
          theme: OledTheme.buildTheme(prefs: const UserProfilePrefs()),
          home: HomeScreen(
            initialSession: session,
            initialCachedData: dash,
            initialSchoolYearSchedule:
                SchoolYearScheduleService.buildNationalHungarianSchedule(2026),
            initialDismissedUnexcusedIds: const <String>{},
            initialWrappedBannerDismissed: true,
            kretaClient: _StubKretaClient((_) => dash),
            prefs: const UserProfilePrefs(),
            onPrefsChanged: (_) {},
            onLogout: () async {},
            clock: () => DateTime(2026, 12, 15, 10, 0),
          ),
        ),
      );
      // On the VERY FIRST frame (zero async waiting), the banner is already visible!
      expect(find.textContaining('Igazolatlan'), findsWidgets);
    },
  );
}
