import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lgw;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tinta_naplo/main.dart' as app_main;
import 'package:tinta_naplo/providers/app_providers.dart';
import 'package:tinta_naplo/screens/grades_screen.dart';
import 'package:tinta_naplo/screens/home_screen.dart';
import 'package:tinta_naplo/services/grade_streak_service.dart';
import 'package:tinta_naplo/services/kreta_client.dart';
import 'package:tinta_naplo/services/token_storage_service.dart';
import 'package:tinta_naplo/theme/oled_theme.dart';
import 'package:tinta_naplo/widgets/animation_helpers.dart';
import 'package:tinta_naplo/widgets/christmas_snowfall_overlay.dart';
import 'package:tinta_naplo/widgets/expandable_profile_card.dart';
import 'package:tinta_naplo/widgets/frosted_inspection_modal.dart';
import 'package:tinta_naplo/widgets/glass_card.dart';
import 'package:tinta_naplo/widgets/grade_streak_widgets.dart';
import 'package:tinta_naplo/widgets/tinta_liquid_glass.dart';

StoredSession _testSession() => StoredSession(
      accessToken: 'acc-120fps',
      refreshToken: 'ref-120fps',
      idToken: 'id-120fps',
      instituteCode: 'klik-120fps',
      userName: 'tester120',
      expiresAt: DateTime.now().add(const Duration(hours: 2)),
    );

Grade _makeGrade({
  required String uid,
  required String subjectName,
  required int value,
  int dayOffset = 0,
}) {
  final iso = DateTime(2026, 11, 10 + dayOffset, 10, 0)
      .toUtc()
      .toIso8601String();
  return Grade.fromJson({
    'Uid': uid,
    'RogzitesDatuma': iso,
    'KeszitesDatuma': iso,
    'LattamozasDatuma': iso,
    'Tantargy': {
      'Uid': 'sub_$subjectName',
      'Nev': subjectName,
      'Kategoria': {'Uid': 'c', 'Nev': subjectName, 'Leiras': subjectName},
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

class _StaticKretaClient extends KretaClient {
  final DashboardData data;
  _StaticKretaClient(this.data)
      : super(
          httpClient: MockClient((_) async => http.Response('[]', 200)),
          storage: const TokenStorageService(),
        );

  @override
  Future<DashboardData?> loadCachedDashboard(StoredSession session) async =>
      data;

  @override
  Future<DashboardData> fetchDashboardData(
    StoredSession initialSession, {
    DateTime? date,
  }) async =>
      data;
}

Widget _wrapWithProviders({
  required UserProfilePrefs prefs,
  required Widget child,
  List<NavigatorObserver> navigatorObservers = const <NavigatorObserver>[],
}) {
  UserProfilePrefs.syncActiveGlobals(prefs);
  final settings = SettingsProvider(initialPrefs: prefs);
  final theme = ThemeProvider(settings);
  final commute = CommuteProvider(settings);
  return AppProvidersScope(
    settings: settings,
    theme: theme,
    commute: commute,
    child: MaterialApp(
      navigatorObservers: navigatorObservers,
      theme: OledTheme.buildTheme(prefs: prefs),
      home: child,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    TintaLiquidGlassManager.resetForTesting();
    TintaLiquidGlassManager.isShaderFilterSupportedOverride = true;
    UserProfilePrefs.syncActiveGlobals(const UserProfilePrefs());
  });

  tearDown(() {
    TintaLiquidGlassManager.resetForTesting();
  });

  group('Workstream 1: Continuous never-stopping snow, RouteObserver & top-right streak badge', () {
    testWidgets(
      'Snow ticker never pauses across pushed sub-routes, caps default particles cleanly, and wraps in IgnorePointer + RepaintBoundary',
      (tester) async {
        expect(identical(app_main.appRouteObserver, appRouteObserver), isTrue);

        final defaultCtrl = SnowAccumulationController();
        addTearDown(defaultCtrl.dispose);
        expect(defaultCtrl.particles.length, inInclusiveRange(35, 45));

        final ctrl = SnowAccumulationController(particleCount: 24, seed: 7);
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            navigatorObservers: <NavigatorObserver>[appRouteObserver],
            home: Builder(
              builder: (context) => ChristmasSnowOverlay(
                enabled: true,
                controller: ctrl,
                child: Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      key: const ValueKey<String>('push-subroute-btn'),
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const Scaffold(
                              body: Text('SubScreen'),
                            ),
                          ),
                        );
                      },
                      child: const Text('Push'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 50));
        final beforePush = ctrl.frameNotifier.value;
        expect(beforePush, greaterThan(0));

        // Verify both snow CustomPaint layers are wrapped in IgnorePointer + RepaintBoundary.
        for (final layerKey in const <String>[
          'christmas-snow-background-layer',
          'christmas-snow-foreground-layer',
        ]) {
          final snowPaintFinder = find.byKey(ValueKey<String>(layerKey));
          expect(snowPaintFinder, findsOneWidget);
          expect(
            find.ancestor(
              of: snowPaintFinder,
              matching: find.byType(IgnorePointer),
            ),
            findsAtLeastNWidgets(1),
          );
          expect(
            find.ancestor(
              of: snowPaintFinder,
              matching: find.byType(RepaintBoundary),
            ),
            findsAtLeastNWidgets(1),
          );
        }

        // Push second screen -> snowfall keeps running smoothly (never paused)
        await tester.tap(find.byKey(const ValueKey<String>('push-subroute-btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('SubScreen'), findsOneWidget);

        final whileCoveredStart = ctrl.frameNotifier.value;
        await tester.pump(const Duration(milliseconds: 60));
        await tester.pump(const Duration(milliseconds: 60));
        expect(ctrl.frameNotifier.value, greaterThan(whileCoveredStart));

        // Pop back -> snowfall remains active and glass rebind counter increments
        Navigator.of(tester.element(find.text('SubScreen'))).pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        final revBefore = TintaLiquidGlassManager.glassRebindRevision.value;
        TintaLiquidGlassManager.forceGlassRebindAndResume();
        expect(
          TintaLiquidGlassManager.glassRebindRevision.value,
          greaterThan(revBefore),
        );

        final afterPopStart = ctrl.frameNotifier.value;
        await tester.pump(const Duration(milliseconds: 60));
        await tester.pump(const Duration(milliseconds: 60));
        expect(ctrl.frameNotifier.value, greaterThan(afterPopStart));
      },
    );

    testWidgets(
      'Top-right GradeStreakHeaderPill shows ONLY flame + count and switches border neutral gray (0) -> vibrant red (>= 1)',
      (tester) async {
        const accountKey = 'streak_header_test_acct';
        await GradeStreakService.instance.saveConfig(
          accountKey,
          const GradeStreakConfig(devBonusFreezes: 4),
        );
        addTearDown(() async {
          await GradeStreakService.instance.saveConfig(
            accountKey,
            const GradeStreakConfig(),
          );
        });

        final prefsZero = const UserProfilePrefs();

        // 1) Streak == 0 (even with 4 freezes available): neutral gray outline, zero snowflake/dot
        await tester.pumpWidget(
          _wrapWithProviders(
            prefs: prefsZero,
            child: Scaffold(
              body: Center(
                child: GradeStreakHeaderPill(
                  allGrades: const <Grade>[],
                  omissions: const <Omission>[],
                  accountKey: accountKey,
                  prefs: prefsZero,
                  compact: true,
                  headerMode: true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byIcon(Icons.local_fire_department_rounded),
          findsOneWidget,
        );
        expect(find.text('0'), findsOneWidget);
        expect(find.byIcon(Icons.ac_unit_rounded), findsNothing);
        expect(find.text('4'), findsNothing);

        final pillZero = find.byKey(const ValueKey<String>('grade-streak-header-pill'));
        final containerZero = tester.widget<Container>(
          find.descendant(of: pillZero, matching: find.byType(Container)).first,
        );
        final decZero = containerZero.decoration! as BoxDecoration;
        final borderZero = decZero.border! as Border;
        expect(borderZero.top.color, isNot(equals(const Color(0xFFEF4444))));

        // 2) Streak >= 1: vibrant red outline (#EF4444), still NO snowflake/freeze count
        final grades = <Grade>[
          _makeGrade(uid: 's1', subjectName: 'Matematika', value: 5, dayOffset: 0),
          _makeGrade(uid: 's2', subjectName: 'Fizika', value: 5, dayOffset: 1),
        ];
        await tester.pumpWidget(
          _wrapWithProviders(
            prefs: prefsZero,
            child: Scaffold(
              body: Center(
                child: GradeStreakHeaderPill(
                  allGrades: grades,
                  omissions: const <Omission>[],
                  accountKey: accountKey,
                  prefs: prefsZero,
                  compact: true,
                  headerMode: true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('2'), findsOneWidget);
        expect(find.byIcon(Icons.ac_unit_rounded), findsNothing);
        expect(find.text('4'), findsNothing);

        final containerActive = tester.widget<Container>(
          find.descendant(of: pillZero, matching: find.byType(Container)).first,
        );
        final decActive = containerActive.decoration! as BoxDecoration;
        final borderActive = decActive.border! as Border;
        expect(borderActive.top.color, equals(const Color(0xFFEF4444)));
      },
    );
  });

  group('Workstream 2: Root PageView lock & programmatic tab sync', () {
    testWidgets(
      'Bottom nav tap switches destination cleanly with NeverScrollableScrollPhysics on root PageView',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final session = _testSession();
        final data = DashboardData(
          student: null,
          todaysLessons: const <Lesson>[],
          allGrades: <Grade>[
            _makeGrade(uid: 'g-1', subjectName: 'Matematika', value: 5),
          ],
          latestGrades: <Grade>[
            _makeGrade(uid: 'g-1', subjectName: 'Matematika', value: 5),
          ],
          homeworks: const <Homework>[],
          tests: const <Test>[],
          activeSession: session,
        );
        final prefs = const UserProfilePrefs(liquidGlassEnabled: true)
            .withDevRealLiquidGlassEnabled(true)
            .withHorizontalSwipeTarget(HorizontalSwipeTarget.mainTabs);

        int lastReportedTab = 0;

        await tester.pumpWidget(
          _wrapWithProviders(
            prefs: prefs,
            navigatorObservers: <NavigatorObserver>[appRouteObserver],
            child: HomeScreen(
              initialSession: session,
              initialCachedData: data,
              kretaClient: _StaticKretaClient(data),
              prefs: prefs,
              onPrefsChanged: (_) {},
              onLogout: () async {},
              onTabChanged: (idx) => lastReportedTab = idx,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 350));

        final pageViewFinder =
            find.byKey(const ValueKey<String>('main-tabs-pageview'));
        expect(
          tester.widget<PageView>(pageViewFinder).physics,
          isA<NeverScrollableScrollPhysics>(),
        );

        // Tap bottom nav tab index 2 (Órarend or Továbbiak) directly via GlassTabBar
        final glassBar = tester.widget<lgw.GlassTabBar>(
          find.byKey(const ValueKey<String>('real-glass-bottom-nav-bar')),
        );
        glassBar.onTabSelected(2);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(lastReportedTab, equals(2));

        // Drain background timers cleanly for FakeAsync
        await tester.pump(const Duration(seconds: 20));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 20));
      },
    );
  });

  group('Workstream 3: Continuous snow across modals & lifecycle, lazy ListView, and classy Christmas M3', () {
    testWidgets(
      'Opening a modal uses static black54 barrier with zero BackdropFilter while snow keeps falling smoothly',
      (tester) async {
        final ctrl = SnowAccumulationController(particleCount: 20, seed: 3);
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            navigatorObservers: <NavigatorObserver>[appRouteObserver],
            home: Builder(
              builder: (context) => ChristmasSnowOverlay(
                enabled: true,
                controller: ctrl,
                child: Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      key: const ValueKey<String>('open-modal-btn'),
                      onPressed: () {
                        showFloatingGlassSheet<void>(
                          context: context,
                          builder: (_) => const FrostedBottomSheetSurface(
                            useStaticSurface: true,
                            child: SizedBox(
                              height: 120,
                              child: Center(child: Text('ModalContent')),
                            ),
                          ),
                        );
                      },
                      child: const Text('OpenModal'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 60));

        await tester.tap(find.byKey(const ValueKey<String>('open-modal-btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.text('ModalContent'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(FrostedBottomSheetSurface),
            matching: find.byType(BackdropFilter),
          ),
          findsNothing,
        );

        final modalRoute = ModalRoute.of(
          tester.element(find.text('ModalContent')),
        )!;
        expect(modalRoute.barrierColor, equals(Colors.black54));

        // Snow keeps falling smoothly even while modal sheet is open
        final whileModalTicks = ctrl.frameNotifier.value;
        await tester.pump(const Duration(milliseconds: 60));
        await tester.pump(const Duration(milliseconds: 60));
        expect(ctrl.frameNotifier.value, greaterThan(whileModalTicks));

        Navigator.of(tester.element(find.text('ModalContent'))).pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        final afterCloseTicks = ctrl.frameNotifier.value;
        await tester.pump(const Duration(milliseconds: 60));
        await tester.pump(const Duration(milliseconds: 60));
        expect(ctrl.frameNotifier.value, greaterThan(afterCloseTicks));
      },
    );

    testWidgets(
      'Streak & Scholarship modals use lazy ListView.builder instead of SingleChildScrollView',
      (tester) async {
        const accountKey = 'streak_modal_lazy_acct';
        await GradeStreakService.instance.saveConfig(
          accountKey,
          const GradeStreakConfig(),
        );

        final grades = <Grade>[
          _makeGrade(uid: 'm1', subjectName: 'Matematika', value: 5, dayOffset: 0),
          _makeGrade(uid: 'm2', subjectName: 'Fizika', value: 4, dayOffset: 1),
          _makeGrade(uid: 'm3', subjectName: 'Történelem', value: 4, dayOffset: 2),
        ];
        final prefs = const UserProfilePrefs();

        await tester.pumpWidget(
          _wrapWithProviders(
            prefs: prefs,
            navigatorObservers: <NavigatorObserver>[appRouteObserver],
            child: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    key: const ValueKey<String>('open-streak-modal-btn'),
                    onPressed: () {
                      showGradeStreakBreakdownModal(
                        context,
                        allGrades: grades,
                        omissions: const <Omission>[],
                        accountKey: accountKey,
                        prefs: prefs,
                      );
                    },
                    child: const Text('OpenStreak'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('open-streak-modal-btn')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('grade-streak-breakdown-list')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('grade-streak-breakdown-sheet')),
            matching: find.byType(ListView),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('grade-streak-breakdown-sheet')),
            matching: find.byType(SingleChildScrollView),
          ),
          findsNothing,
        );

        Navigator.of(
          tester.element(find.byKey(const ValueKey<String>('grade-streak-breakdown-list'))),
        ).pop();
        await tester.pumpAndSettle();

        // Now verify GradesScreen Scholarship calculator modal uses lazy ListView
        await tester.pumpWidget(
          _wrapWithProviders(
            prefs: prefs,
            navigatorObservers: <NavigatorObserver>[appRouteObserver],
            child: GradesScreen(
              allGrades: grades,
              prefs: prefs,
              onPrefsChanged: (_) {},
              onRefresh: () async {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Összesített súlyozott átlag'));
        await tester.pumpAndSettle();

        final scholarshipList =
            find.byKey(const ValueKey<String>('scholarship-scroll-view'));
        expect(scholarshipList, findsOneWidget);
        expect(tester.widget<ListView>(scholarshipList), isA<ListView>());
        expect(
          find.descendant(
            of: find.byType(FrostedBottomSheetSurface),
            matching: find.byType(SingleChildScrollView),
          ),
          findsNothing,
        );
      },
    );

    testWidgets(
      'Snowfall ticker continues across AppLifecycleState transitions and never stalls',
      (tester) async {
        final ctrl = SnowAccumulationController(particleCount: 16, seed: 9);
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            navigatorObservers: <NavigatorObserver>[appRouteObserver],
            home: ChristmasSnowOverlay(
              enabled: true,
              controller: ctrl,
              child: const Scaffold(body: Text('LifecycleTest')),
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 50));
        expect(ctrl.frameNotifier.value, greaterThan(0));

        // AppLifecycleState.inactive (e.g. predictive-back / app switcher) must NOT halt snow
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        TintaLiquidGlassManager.setAppForeground(false);
        await tester.pump();

        final inactiveCount = ctrl.frameNotifier.value;
        await tester.pump(const Duration(milliseconds: 60));
        await tester.pump(const Duration(milliseconds: 60));
        expect(ctrl.frameNotifier.value, greaterThan(inactiveCount));

        // Full background pause -> resume must continue automatically without any manual restart
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        TintaLiquidGlassManager.setAppForeground(true);
        final resumedStart = ctrl.frameNotifier.value;
        await tester.pump(const Duration(milliseconds: 60));
        await tester.pump(const Duration(milliseconds: 60));
        expect(ctrl.frameNotifier.value, greaterThan(resumedStart));
      },
    );

    testWidgets(
      'Classy Material 3 Christmas mode keeps crisp #111413 OLED cards, #25322D frost hairline, and zero card snow caps',
      (tester) async {
        const christmasPrefs = UserProfilePrefs(
          themeStyle: AppThemeStyle.oledPureBlack,
          liquidGlassEnabled: false,
          christmasModeEnabled: true,
        );
        final theme = OledTheme.buildTheme(prefs: christmasPrefs);
        expect(theme.scaffoldBackgroundColor, Colors.black);
        expect(theme.colorScheme.surfaceContainer, const Color(0xFF111413));

        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: const Scaffold(
              body: Column(
                children: [
                  ChristmasSnowCap(
                    key: ValueKey<String>('plain-snow-cap'),
                    enabled: true,
                    child: Text('No Cap Paint'),
                  ),
                  SoftGlassCard(
                    prefs: christmasPrefs,
                    child: Text('Festive Calm Card'),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();

        // ChristmasSnowCap is a clean pass-through with zero CustomPaint / SnowAccumulatingCard
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('plain-snow-cap')),
            matching: find.byType(CustomPaint),
          ),
          findsNothing,
        );
        expect(find.byType(SnowAccumulatingCard), findsNothing);

        final cardContainer = tester.widget<Container>(
          find.descendant(
            of: find.byType(SoftGlassCard),
            matching: find.byType(Container),
          ),
        );
        final cardDeco = cardContainer.decoration! as BoxDecoration;
        expect(cardDeco.color, const Color(0xFF111413));
        expect(
          (cardDeco.border! as Border).top.color,
          OledTheme.christmasFrostHairlineDark,
        );
      },
    );

    testWidgets(
      'Home feed groups day entries without hiding distinct exams/homeworks and keeps compact M3 nav bar',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final session = _testSession();
        final today = DateTime.now();
        final tomorrow = today.add(const Duration(days: 1));
        final data = DashboardData(
          student: null,
          todaysLessons: const <Lesson>[],
          allGrades: <Grade>[
            _makeGrade(uid: 'h-g1', subjectName: 'Matematika', value: 5, dayOffset: 0),
          ],
          latestGrades: <Grade>[
            _makeGrade(uid: 'h-g1', subjectName: 'Matematika', value: 5, dayOffset: 0),
          ],
          homeworks: <Homework>[
            Homework(
              uid: 'hw-1',
              subject: Subject(
                uid: 'sub-m',
                name: 'Matematika',
                category: NameUidDesc(uid: 'm', name: 'Matematika', description: 'Matematika'),
                sortIndex: 0,
              ),
              subjectName: 'Matematika',
              teacherName: 'Tanár 1',
              description: 'Első feladat',
              startDate: today,
              dueDate: today,
              creationDate: today,
              isCreatedByTeacher: true,
              isDone: false,
              canBeSubmitted: false,
              classGroup: UidObj(uid: 'cg-1'),
              canAttach: false,
            ),
            Homework(
              uid: 'hw-2',
              subject: Subject(
                uid: 'sub-m',
                name: 'Matematika',
                category: NameUidDesc(uid: 'm', name: 'Matematika', description: 'Matematika'),
                sortIndex: 0,
              ),
              subjectName: 'Matematika',
              teacherName: 'Tanár 1',
              description: 'Második feladat',
              startDate: tomorrow,
              dueDate: tomorrow,
              creationDate: tomorrow,
              isCreatedByTeacher: true,
              isDone: false,
              canBeSubmitted: false,
              classGroup: UidObj(uid: 'cg-1'),
              canAttach: false,
            ),
          ],
          tests: <Test>[
            Test(
              uid: 't-1',
              date: today,
              reportDate: today,
              teacherName: 'Tanár 2',
              lessonNumber: 1,
              subject: Subject(
                uid: 'sub-f',
                name: 'Fizika',
                category: NameUidDesc(uid: 'f', name: 'Fizika', description: 'Fizika'),
                sortIndex: 1,
              ),
              subjectName: 'Fizika',
              theme: 'Mechanika dolgozat',
              method: NameUidDesc(uid: 'm1', name: 'Írásbeli', description: 'Írásbeli'),
              classGroup: UidObj(uid: 'cg-1'),
            ),
            Test(
              uid: 't-2',
              date: tomorrow,
              reportDate: tomorrow,
              teacherName: 'Tanár 2',
              lessonNumber: 2,
              subject: Subject(
                uid: 'sub-f',
                name: 'Fizika',
                category: NameUidDesc(uid: 'f', name: 'Fizika', description: 'Fizika'),
                sortIndex: 1,
              ),
              subjectName: 'Fizika',
              theme: 'Optika dolgozat',
              method: NameUidDesc(uid: 'm1', name: 'Írásbeli', description: 'Írásbeli'),
              classGroup: UidObj(uid: 'cg-1'),
            ),
          ],
          activeSession: session,
        );
        const m3Prefs = UserProfilePrefs(
          themeStyle: AppThemeStyle.oledPureBlack,
          liquidGlassEnabled: false,
        );
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          _wrapWithProviders(
            prefs: m3Prefs,
            navigatorObservers: <NavigatorObserver>[appRouteObserver],
            child: HomeScreen(
              initialSession: session,
              initialCachedData: data,
              kretaClient: _StaticKretaClient(data),
              prefs: m3Prefs,
              onPrefsChanged: (_) {},
              onLogout: () async {},
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 350));

        // Stable nav blur shell + persistent tab viewport RepaintBoundary
        expect(
          find.byKey(const ValueKey<String>('floating-bottom-nav-blur-shell')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('home-tab-content-boundary')),
          findsOneWidget,
        );

        // Grouped day cards are rendered and ALL distinct entries remain visible
        expect(
          find.byWidgetPredicate(
            (w) =>
                w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>)
                    .value
                    .startsWith('home-day-group-card-'),
          ),
          findsAtLeastNWidgets(1),
        );
        expect(find.textContaining('Mechanika dolgozat'), findsOneWidget);
        expect(find.textContaining('Optika dolgozat'), findsOneWidget);
        expect(find.textContaining('Első feladat'), findsOneWidget);
        expect(find.textContaining('Második feladat'), findsOneWidget);

        // Zero-gap concentric 7px nav pill padding & matching scaled slot pill geometry on Android
        final navGlass = tester.widget<LiquidGlassSurface>(
          find.byKey(const ValueKey<String>('floating-bottom-nav-glass')),
        );
        expect(navGlass.padding, equals(const EdgeInsets.all(7.0)));
        expect(navGlass.borderRadius, equals(BorderRadius.circular(34.0)));
        final pillTrack = tester.widget<LiquidSpringPillTrack>(
          find.descendant(
            of: find.byKey(const ValueKey<String>('floating-bottom-nav-glass')),
            matching: find.byType(LiquidSpringPillTrack),
          ),
        );
        expect(pillTrack.height, closeTo(54.0, 0.01));
        expect(pillTrack.pillHeight, closeTo(54.0, 0.01));
        final navRect = tester.getRect(
          find.byKey(const ValueKey<String>('floating-bottom-nav-glass')),
        );
        expect(navRect.height, closeTo(68.0, 0.01));
        expect(navRect.left, closeTo(24.0, 0.01));
        expect(
          tester.view.physicalSize.width / tester.view.devicePixelRatio -
              navRect.right,
          closeTo(24.0, 0.01),
        );
        final activePillRect = tester.getRect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('floating-bottom-nav-glass')),
            matching: find.byType(Material3TonalPillSurface),
          ),
        );
        expect(activePillRect.left - navRect.left, closeTo(7.0, 0.01));
        expect(activePillRect.top - navRect.top, closeTo(7.0, 0.01));
        expect(navRect.bottom - activePillRect.bottom, closeTo(7.0, 0.01));

        // Upcoming exams section header uses clean typography (no orange icon)
        expect(find.text('Közelgő számonkérések'), findsOneWidget);
        expect(find.byIcon(Icons.event_note_rounded), findsNothing);

        // Exam rows use unified 44dp circular badges matching Android Hero modal parity
        final examBadgeFinder = find.byKey(
          const ValueKey<String>('exam-card-subject-badge-t-2'),
        );
        expect(examBadgeFinder, findsOneWidget);
        final examBadgeSize = tester.getSize(examBadgeFinder);
        expect(examBadgeSize.width, closeTo(44.0, 0.01));
        expect(examBadgeSize.height, closeTo(44.0, 0.01));
        final examBadgeBox = tester.widget<Container>(
          find.descendant(
            of: examBadgeFinder,
            matching: find.byType(Container),
          ),
        );
        final examBadgeDeco = examBadgeBox.decoration! as BoxDecoration;
        expect(examBadgeDeco.shape, BoxShape.circle);
        expect(examBadgeDeco.border, isNotNull);

        // Smooth sub-tab filtering without heavy PageView
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('home-subtab-swipe')),
            matching: find.byType(PageView),
          ),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('home-feed-filtered-list')),
          findsOneWidget,
        );

        // Reactive card snow is OFF by default even when Christmas mode is toggled on
        expect(m3Prefs.christmasReactiveCardSnowEnabled, isFalse);

        await tester.pump(const Duration(seconds: 20));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 20));
      },
    );

    testWidgets(
      'Vertical scroll injects damped gust physics into snowfall and reactive card snow toggle wraps day cards cleanly',
      (tester) async {
        final ctrl = SnowAccumulationController(particleCount: 24, seed: 5);
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ChristmasSnowOverlay(
                enabled: true,
                controller: ctrl,
                child: ListView.builder(
                  itemCount: 30,
                  itemBuilder: (_, i) => ListTile(title: Text('Row $i')),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 32));

        final sampleFlake = ctrl.particles.firstWhere((p) => !p.isBackground);
        final baseY = sampleFlake.y = 0.50;

        // Upward drag (scroll down) gusts/lifts snowflakes upward relative to calm fall
        await tester.drag(find.byType(ListView), const Offset(0, -180));
        await tester.pump(const Duration(milliseconds: 16));
        final afterScrollY = sampleFlake.y;
        expect(afterScrollY, lessThan(baseY));

        // Reactive card snow setting: disabled -> no SnowAccumulatingCard; enabled -> mounted on SoftGlassCard(reactiveSnow: true)
        const offPrefs = UserProfilePrefs(
          christmasModeEnabled: true,
          christmasReactiveCardSnowEnabled: false,
        );
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: ChristmasSnowOverlay(
                enabled: true,
                child: SoftGlassCard(
                  prefs: offPrefs,
                  reactiveSnow: true,
                  child: SizedBox(height: 60, child: Text('SnowOff')),
                ),
              ),
            ),
          ),
        );
        expect(find.byType(SnowAccumulatingCard), findsNothing);

        const onPrefs = UserProfilePrefs(
          christmasModeEnabled: true,
          christmasReactiveCardSnowEnabled: true,
        );
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: ChristmasSnowOverlay(
                enabled: true,
                child: SoftGlassCard(
                  prefs: onPrefs,
                  reactiveSnow: true,
                  child: SizedBox(height: 60, child: Text('SnowOn')),
                ),
              ),
            ),
          ),
        );
        expect(find.byType(SnowAccumulatingCard), findsOneWidget);
      },
    );

    testWidgets(
      'Decluttered profile bottom sheet removes Streak pill & Wear banner while keeping tight menu tiles',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final session = _testSession();
        const prefs = UserProfilePrefs();
        await tester.pumpWidget(
          _wrapWithProviders(
            prefs: prefs,
            child: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => showStreamlinedProfileSheet(
                    context: context,
                    student: null,
                    session: session,
                    prefs: prefs,
                    onPrefsChanged: (_) {},
                    onOpenMessages: () {},
                    onOpenFullSettings: () {},
                  ),
                  child: const Text('OpenProfile'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('OpenProfile'));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('grade-streak-header-pill')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('profile-wear-sync-card')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('profile-messages-tile')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('profile-school-year-tile')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('profile-settings-tile')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Landscape mode renders 56dp left nav rail, two-pane Home, master-detail split screens, and 560dp constrained modals',
      (tester) async {
        tester.view.physicalSize = const Size(920, 440);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final now = DateTime.now();
        final session = _testSession();
        final subject = Subject(
          uid: 'sub-math',
          name: 'Matematika',
          category: NameUidDesc(uid: 'm', name: 'Matematika', description: 'Matematika'),
          sortIndex: 0,
        );
        final data = DashboardData(
          student: null,
          todaysLessons: <Lesson>[
            Lesson(
              uid: 'l-1',
              date: now.toIso8601String(),
              start: now.add(const Duration(hours: 1)),
              end: now.add(const Duration(hours: 1, minutes: 45)),
              name: 'Matematika',
              subject: subject,
              teacher: 'Teszt Tanár',
              roomName: '101',
              lessonNumber: 1,
              type: NameUidDesc(uid: 'tp', name: 'Tanóra', description: 'Tanóra'),
              state: NameUidDesc(uid: 'st', name: 'Megtartott', description: 'Megtartott'),
              canStudentEditHomework: false,
              isHomeworkComplete: false,
              attachments: const <NameUid>[],
              isDigitalLesson: false,
              digitalSupportDeviceTypeList: const <String>[],
              createdAt: now,
              lastModifiedAt: now,
            ),
          ],
          allGrades: <Grade>[
            _makeGrade(uid: 'g-1', subjectName: 'Matematika', value: 5),
          ],
          latestGrades: <Grade>[
            _makeGrade(uid: 'g-1', subjectName: 'Matematika', value: 5),
          ],
          homeworks: const <Homework>[],
          tests: const <Test>[],
          omissions: const <Omission>[],
          messages: <KretaMessage>[
            KretaMessage(
              uid: 'msg-1',
              subject: 'Üdvözlet',
              body: 'Üdvözlünk fekvő módban!',
              sender: 'Igazgató',
              sentAt: now,
              isRead: true,
              detailsLoaded: true,
            ),
          ],
          activeSession: session,
        );
        const prefs = UserProfilePrefs(
          themeStyle: AppThemeStyle.oledPureBlack,
          liquidGlassEnabled: false,
        );

        int lastTab = 0;
        await tester.pumpWidget(
          _wrapWithProviders(
            prefs: prefs,
            navigatorObservers: <NavigatorObserver>[appRouteObserver],
            child: HomeScreen(
              initialSession: session,
              initialCachedData: data,
              kretaClient: _StaticKretaClient(data),
              prefs: prefs,
              onPrefsChanged: (_) {},
              onLogout: () async {},
              onTabChanged: (idx) => lastTab = idx,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 350));

        // Left floating rail (56dp wide) replaces bottom bar, plus Home 2-pane split
        expect(
          find.byKey(const ValueKey<String>('floating-bottom-nav-blur-shell')),
          findsNothing,
        );
        final railFinder = find.byKey(
          const ValueKey<String>('landscape-floating-nav-rail'),
        );
        expect(railFinder, findsOneWidget);
        expect(tester.getSize(railFinder).width, closeTo(56.0, 0.01));
        final railPillFinder = find.descendant(
          of: railFinder,
          matching: find.byType(Material3TonalPillSurface),
        );
        expect(tester.getSize(railPillFinder).width, closeTo(48.0, 0.01));
        expect(tester.getSize(railPillFinder).height, closeTo(48.0, 0.01));
        expect(
          find.byKey(const ValueKey<String>('home-landscape-two-pane')),
          findsOneWidget,
        );

        Future<void> tapRailDestination(BottomNavDestination dest) async {
          await tester.tap(
            find.descendant(
              of: railFinder,
              matching: find.byIcon(dest.icon),
            ),
          );
          for (int i = 0; i < 6; i++) {
            await tester.pump(const Duration(milliseconds: 80));
          }
        }

        // Switch to Grades tab -> master-detail split rendered
        await tapRailDestination(BottomNavDestination.grades);
        expect(lastTab, equals(1));
        final pv = tester.widget<PageView>(
          find.byKey(const ValueKey<String>('main-tabs-pageview')),
        );
        expect(pv.controller?.page, closeTo(1.0, 0.1));
        expect(find.byType(GradesScreen), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('grades-landscape-split')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('grades-landscape-right-pane')),
          findsOneWidget,
        );

        // Switch to Timetable tab -> master-detail split rendered
        await tapRailDestination(BottomNavDestination.timetable);
        expect(
          find.byKey(const ValueKey<String>('timetable-landscape-split')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('timetable-landscape-right-pane')),
          findsOneWidget,
        );

        // Switch to Absences/More tab -> master-detail split rendered
        await tapRailDestination(BottomNavDestination.absences);
        expect(
          find.byKey(const ValueKey<String>('attendance-landscape-split')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('attendance-landscape-right-pane')),
          findsOneWidget,
        );

        // Open Streak modal in landscape -> centered and constrained <= 560dp
        await tapRailDestination(BottomNavDestination.home);
        await tester.tap(
          find.byKey(const ValueKey<String>('grade-streak-header-pill')),
        );
        await tester.pumpAndSettle();
        final sheetSize = tester.getSize(find.byType(FrostedBottomSheetSurface));
        expect(sheetSize.width, lessThanOrEqualTo(560.0));

        await tester.pump(const Duration(seconds: 20));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 20));
      },
    );
  });
}
