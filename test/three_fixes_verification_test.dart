import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tinta_naplo/providers/app_providers.dart';
import 'package:tinta_naplo/screens/grades_screen.dart';
import 'package:tinta_naplo/screens/home_screen.dart';
import 'package:tinta_naplo/screens/school_year_schedule_screen.dart';
import 'package:tinta_naplo/screens/tinta_wrapped_screen.dart';
import 'package:tinta_naplo/services/kreta_client.dart';
import 'package:tinta_naplo/services/school_year_schedule_service.dart';
import 'package:tinta_naplo/services/token_storage_service.dart';
import 'package:tinta_naplo/theme/oled_theme.dart';
import 'package:tinta_naplo/widgets/animation_helpers.dart';
import 'package:tinta_naplo/widgets/bug_report_sheet.dart';
import 'package:tinta_naplo/widgets/frosted_inspection_modal.dart';
import 'package:tinta_naplo/widgets/native_ios_glass.dart';
import 'package:tinta_naplo/widgets/tinta_liquid_glass.dart';

StoredSession _session() => StoredSession(
      accessToken: 't',
      refreshToken: 'r',
      idToken: 'i',
      instituteCode: 'inst',
      userName: 'student',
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

Widget _wrapApp({
  required UserProfilePrefs prefs,
  required Widget child,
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
      themeMode: ThemeMode.dark,
      theme: ThemeData.light(),
      darkTheme: OledTheme.buildTheme(prefs: prefs),
      home: child,
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    TintaLiquidGlassManager.resetForTesting();
    TintaLiquidGlassManager.isShaderFilterSupportedOverride = false;
    UserProfilePrefs.syncActiveGlobals(const UserProfilePrefs());
  });

  testWidgets(
    'Fix 1: Monthly Wrapped auto-popup launch button closes popup and opens TintaWrappedScreen for previous month',
    (tester) async {
      tester.view.physicalSize = const Size(520, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final prefs = const UserProfilePrefs(liquidGlassEnabled: true)
          .withExtra('demoModeEnabled', true);
      final jan1 = DateTime(2027, 1, 1, 10, 0);
      final decGrades = [
        _grade(5, DateTime(2026, 12, 10)),
        _grade(4, DateTime(2026, 12, 18)),
      ];
      final data = DashboardData(
        student: null,
        todaysLessons: const <Lesson>[],
        allGrades: decGrades,
        latestGrades: decGrades,
        homeworks: const <Homework>[],
        tests: const <Test>[],
        omissions: const <Omission>[],
        activeSession: _session(),
      );

      await tester.pumpWidget(
        _wrapApp(
          prefs: prefs,
          child: HomeScreen(
            initialSession: _session(),
            initialCachedData: data,
            kretaClient: KretaClient(),
            prefs: prefs,
            clock: () => jan1,
            onPrefsChanged: (_) {},
            onLogout: () {},
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      expect(
        find.byKey(const ValueKey<String>('monthly-recap-auto-prompt-sheet')),
        findsOneWidget,
      );
      expect(find.text('2026. december'), findsOneWidget);

      final launchBtn = find.byKey(
        const ValueKey<String>('monthly-recap-auto-prompt-launch-btn'),
      );
      expect(launchBtn, findsOneWidget);
      await tester.tap(launchBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump(const Duration(milliseconds: 450));

      expect(
        find.byKey(const ValueKey<String>('monthly-recap-auto-prompt-sheet')),
        findsNothing,
      );
      expect(find.byType(TintaWrappedScreen), findsOneWidget);
      expect(find.textContaining('Havi Összefoglaló'), findsWidgets);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 20));
    },
  );

  testWidgets(
    'Fix 1 (iOS): Monthly Wrapped auto-popup uses NativeIosGlassButton on native iOS',
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    (tester) async {
      tester.view.physicalSize = const Size(520, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      NativeIosLiquidGlassSurface.useNativeIosPlatformViewOverride = true;
      addTearDown(() {
        NativeIosLiquidGlassSurface.useNativeIosPlatformViewOverride = null;
      });

      final prefs = const UserProfilePrefs(liquidGlassEnabled: true)
          .withExtra('demoModeEnabled', true);
      final jan1 = DateTime(2027, 1, 1, 10, 0);

      await tester.pumpWidget(
        _wrapApp(
          prefs: prefs,
          child: HomeScreen(
            initialSession: _session(),
            kretaClient: KretaClient(),
            prefs: prefs,
            clock: () => jan1,
            onPrefsChanged: (_) {},
            onLogout: () {},
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      final launchBtn = find.byKey(
        const ValueKey<String>('monthly-recap-auto-prompt-launch-btn'),
      );
      expect(launchBtn, findsOneWidget);
      expect(tester.widget(launchBtn), isA<NativeIosGlassButton>());

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 20));
    },
  );

  testWidgets(
    'Fix 2: Scholarship Calculator grade average chart expands and collapses smoothly with SizeTransition + FadeTransition',
    (tester) async {
      const prefs = UserProfilePrefs(liquidGlassEnabled: true);
      final grades = [
        _grade(5, DateTime(2026, 11, 2)),
        _grade(4, DateTime(2026, 11, 10)),
        _grade(5, DateTime(2026, 11, 18)),
        _grade(3, DateTime(2026, 11, 25)),
      ];

      await tester.pumpWidget(
        _wrapApp(
          prefs: prefs,
          child: Scaffold(
            body: ScholarshipCalculatorTab(
              allGrades: grades,
              prefs: prefs,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final toggle = find.byKey(
        const ValueKey<String>('grade-distribution-expand-toggle'),
      );
      expect(toggle, findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('scholarship-trend-chart-collapsed')),
        findsOneWidget,
      );

      // Expand and sample mid-animation.
      await tester.tap(toggle);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 110));

      final sizeTransition = tester.widget<SizeTransition>(
        find.descendant(
          of: find.byKey(
            const ValueKey<String>('scholarship-chart-expand-animation'),
          ),
          matching: find.byType(SizeTransition),
        ),
      );
      final fadeTransition = tester.widget<FadeTransition>(
        find.descendant(
          of: find.byKey(
            const ValueKey<String>('scholarship-chart-expand-animation'),
          ),
          matching: find.byType(FadeTransition),
        ),
      );
      expect(sizeTransition.sizeFactor.value, greaterThan(0.0));
      expect(sizeTransition.sizeFactor.value, lessThan(1.0));
      expect(fadeTransition.opacity.value, greaterThan(0.0));
      expect(fadeTransition.opacity.value, lessThan(1.0));

      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('scholarship-trend-chart-expanded')),
        findsOneWidget,
      );

      // Collapse and sample mid-animation.
      await tester.tap(toggle);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final closingSize = tester.widget<SizeTransition>(
        find.descendant(
          of: find.byKey(
            const ValueKey<String>('scholarship-chart-expand-animation'),
          ),
          matching: find.byType(SizeTransition),
        ),
      );
      expect(closingSize.sizeFactor.value, greaterThan(0.0));
      expect(closingSize.sizeFactor.value, lessThan(1.0));

      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('scholarship-trend-chart-collapsed')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Fix 3 (iOS): Segmented bars across Home, Grades, Subject Detail, School Year, and Bug Report use native full-width NativeIosGlassSegmentedBar',
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    (tester) async {
      tester.view.physicalSize = const Size(520, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      NativeIosLiquidGlassSurface.useNativeIosPlatformViewOverride = true;
      addTearDown(() {
        NativeIosLiquidGlassSurface.useNativeIosPlatformViewOverride = null;
      });

      final prefs = const UserProfilePrefs(liquidGlassEnabled: true)
          .withExtra('demoModeEnabled', true);
      final grades = [
        _grade(5, DateTime(2026, 12, 5)),
        _grade(4, DateTime(2026, 12, 12)),
      ];
      final subjects = SubjectGradeSummary.groupBySubject(grades, prefs: prefs);
      final data = DashboardData(
        student: null,
        todaysLessons: const <Lesson>[],
        allGrades: grades,
        latestGrades: grades,
        homeworks: const <Homework>[],
        tests: const <Test>[],
        omissions: const <Omission>[],
        activeSession: _session(),
      );

      // 1. Home filter bar matches card width (16px horizontal padding each side).
      await tester.pumpWidget(
        _wrapApp(
          prefs: prefs,
          child: HomeScreen(
            initialSession: _session(),
            initialCachedData: data,
            kretaClient: KretaClient(),
            prefs: prefs,
            clock: () => DateTime(2027, 1, 5, 10, 0),
            onPrefsChanged: (_) {},
            onLogout: () {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      final homeSeg = find.byType(NativeIosGlassSegmentedBar).first;
      expect(homeSeg, findsOneWidget);
      final homeSegRect = tester.getRect(homeSeg);
      expect(homeSegRect.left, closeTo(16.0, 0.5));
      expect(homeSegRect.right, closeTo(520.0 - 16.0, 0.5));

      // 2. Grades sort bar matches card width (16px horizontal padding each side).
      await tester.pumpWidget(
        _wrapApp(
          prefs: prefs,
          child: Scaffold(
            body: GradesScreen(
              allGrades: grades,
              prefs: prefs,
              onPrefsChanged: (_) {},
              onRefresh: () async {},
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      final gradesSeg = find.byType(NativeIosGlassSegmentedBar).first;
      expect(gradesSeg, findsOneWidget);
      final gradesSegRect = tester.getRect(gradesSeg);
      expect(gradesSegRect.left, closeTo(16.0, 0.5));
      expect(gradesSegRect.right, closeTo(520.0 - 16.0, 0.5));

      // 3. Subject detail target grade bar (2/3/4/5) uses NativeIosGlassSegmentedBar.
      await tester.pumpWidget(
        _wrapApp(
          prefs: prefs,
          child: SubjectGradesDetailScreen(
            summary: subjects.first,
            allSubjects: subjects,
            prefs: prefs,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester
            .widgetList<NativeIosGlassSegmentedBar>(
              find.byType(NativeIosGlassSegmentedBar),
            )
            .any((b) => b.items.length == 4 && b.items.first.label == '2'),
        isTrue,
      );

      // 4. School year schedule filter bar uses NativeIosGlassSegmentedBar.
      await tester.pumpWidget(
        _wrapApp(
          prefs: prefs,
          child: SchoolYearScheduleScreen(
            student: null,
            instituteCode: 'inst',
            prefs: prefs,
            clock: () => DateTime(2027, 1, 5),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(NativeIosGlassSegmentedBar), findsOneWidget);

      // 5. Bug report sheet tabs use NativeIosGlassSegmentedBar.
      await tester.pumpWidget(
        _wrapApp(
          prefs: prefs,
          child: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showBugReportSheet(ctx, prefs: prefs),
                child: const Text('OpenBug'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('OpenBug'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.byType(NativeIosGlassSegmentedBar), findsOneWidget);

      final swiftSrc =
          File('ios/Runner/NativeIosGlassSegmentedBar.swift').readAsStringSync();
      expect(swiftSrc, isNot(contains('ScrollView')));
      expect(swiftSrc, isNot(contains('GlassEffectContainer')));
      expect(swiftSrc, isNot(contains('UIHostingController')));
      expect(swiftSrc, isNot(contains('InlineSubTabBar')));
      expect(swiftSrc, contains('UISegmentedControl'));
      expect(swiftSrc, contains('overrideUserInterfaceStyle'));
      expect(swiftSrc, contains('selectedSegmentTintColor = nil'));
      expect(swiftSrc, contains('apportionsSegmentWidthsByContent = !equalFlex'));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 20));
    },
  );

  test(
    'Fix 4: New Year greeting includes "a Tinta Napló csapata" with no en/em dashes',
    () {
      final schedule = SchoolYearScheduleService.buildNationalHungarianSchedule(
        2026,
      );
      final nye = SchoolYearScheduleService.resolveFestiveHolidayOn(
        DateTime(2026, 12, 31),
        schedule: schedule,
      );
      final ny = SchoolYearScheduleService.resolveFestiveHolidayOn(
        DateTime(2027, 1, 1),
        schedule: schedule,
      );
      expect(nye, isNotNull);
      expect(ny, isNotNull);
      const expectedSubtitle =
          'Sikerekben és ötösökben gazdag boldog új évet kíván a Tinta Napló csapata!';
      expect(nye!.subtitle, expectedSubtitle);
      expect(ny!.subtitle, expectedSubtitle);
      expect(nye.subtitle, isNot(anyOf(contains('–'), contains('—'))));
      expect(ny.subtitle, isNot(anyOf(contains('–'), contains('—'))));

      final wearSrc = File(
        'wear/src/main/kotlin/hu/mlnlbrt/tintanaplo/wear/data/SeasonalAndBreakHelper.kt',
      ).readAsStringSync();
      expect(wearSrc, contains(expectedSubtitle));
      expect(wearSrc, isNot(anyOf(contains('–'), contains('—'))));
    },
  );

  test('Fix 5: Future break card omits "Kitartás" line', () {
    final timetableSrc =
        File('lib/screens/timetable_screen.dart').readAsStringSync();
    expect(timetableSrc, contains(r'Még $daysUntilStart nap van hátra a szünetig.'));
    expect(timetableSrc, isNot(contains('Kitartás, már csak')));
  });

  testWidgets(
    'Fix 6 & 7 (Android): Fireworks render above Home cards anchored at top:0 and switching to/from Home preserves bottom nav bar State',
    (tester) async {
      tester.view.physicalSize = const Size(520, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final prefs = const UserProfilePrefs(liquidGlassEnabled: true)
          .withExtra('demoModeEnabled', true)
          .withExtra('devHomeCardPreviewMode', 'new_year');
      final grades = [_grade(5, DateTime(2026, 12, 10))];
      final data = DashboardData(
        student: null,
        todaysLessons: const <Lesson>[],
        allGrades: grades,
        latestGrades: grades,
        homeworks: const <Homework>[],
        tests: const <Test>[],
        omissions: const <Omission>[],
        activeSession: _session(),
      );

      await tester.pumpWidget(
        _wrapApp(
          prefs: prefs,
          child: HomeScreen(
            initialSession: _session(),
            initialCachedData: data,
            kretaClient: KretaClient(),
            prefs: prefs,
            clock: () => DateTime(2027, 1, 5, 10, 0),
            onPrefsChanged: (_) {},
            onLogout: () {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      // Verify fireworks anchor is pinned at top:0 and ordered AFTER content slot (in front of cards).
      final anchorFinder = find.byKey(
        const ValueKey<String>('home-fireworks-top-anchor'),
      );
      final bodySlotFinder = find.byKey(
        const ValueKey<String>('home-scaffold-body-slot'),
      );
      expect(anchorFinder, findsOneWidget);
      expect(bodySlotFinder, findsOneWidget);
      final anchorPos = tester.widget<Positioned>(anchorFinder);
      expect(anchorPos.top, 0.0);
      expect(anchorPos.left, 0.0);
      expect(anchorPos.right, 0.0);
      expect(anchorPos.bottom, 0.0);

      final hostStack = tester.widget<Stack>(
        find.ancestor(of: anchorFinder, matching: find.byType(Stack)).first,
      );
      final bodyIdx = hostStack.children.indexWhere(
        (w) => w.key == const ValueKey<String>('home-scaffold-body-slot'),
      );
      final fwIdx = hostStack.children.indexWhere(
        (w) => w.key == const ValueKey<String>('home-fireworks-top-anchor'),
      );
      expect(bodyIdx, greaterThanOrEqualTo(0));
      expect(fwIdx, greaterThan(bodyIdx));
      expect(
        find.byKey(const ValueKey<String>('new-year-fireworks-overlay')),
        findsOneWidget,
      );

      // Verify fireworks translate upward 1:1 with Home scroll offset so they
      // scroll out of view with the top of the page instead of hovering over lower cards.
      final translateFinder = find.byKey(
        const ValueKey<String>('home-fireworks-scroll-translate'),
      );
      expect(translateFinder, findsOneWidget);
      final homeScrollFinder = find.byKey(
        const ValueKey<String>('home-loaded-content'),
      );
      if (homeScrollFinder.evaluate().isNotEmpty) {
        final beforeDy = tester.widget<Transform>(translateFinder).transform.storage[13];
        expect(beforeDy, closeTo(0.0, 0.5));
        await tester.drag(homeScrollFinder, const Offset(0, -240));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        final afterDy = tester.widget<Transform>(translateFinder).transform.storage[13];
        expect(afterDy, lessThan(-100.0));
        await tester.drag(homeScrollFinder, const Offset(0, 240));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
      }

      // Capture bottom nav bar State identity on Home, switch to Grades, then back to Home.
      final navStateBefore = tester.state(find.byType(LiquidSpringPillTrack));
      await tester.tap(
        find.descendant(
          of: find.byType(LiquidSpringPillTrack),
          matching: find.byIcon(Icons.star_outline_rounded),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(
        tester.state(find.byType(LiquidSpringPillTrack)),
        same(navStateBefore),
      );
      expect(
        find.byKey(const ValueKey<String>('new-year-fireworks-overlay')),
        findsNothing,
      );

      await tester.tap(
        find.descendant(
          of: find.byType(LiquidSpringPillTrack),
          matching: find.byIcon(Icons.home_outlined),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(
        tester.state(find.byType(LiquidSpringPillTrack)),
        same(navStateBefore),
      );
      expect(
        find.byKey(const ValueKey<String>('new-year-fireworks-overlay')),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 20));
    },
  );

  testWidgets(
    'Fix 8 (Android): LiquidSpringPillTrack and LiquidBubbleTabBar disable vertical clipping and visibly squash against walls',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: OledTheme.buildTheme(
            prefs: const UserProfilePrefs(liquidGlassEnabled: true),
          ),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    LiquidBubbleTabBar(
                      selectedIndex: 0,
                      height: 44,
                      liquidGlassEnabled: true,
                      bubblePhysicsEnabled: true,
                      onSelected: (_) {},
                      items: const [
                        LiquidBubbleTabItem(label: 'A'),
                        LiquidBubbleTabItem(label: 'B'),
                        LiquidBubbleTabItem(label: 'C'),
                      ],
                    ),
                    const SizedBox(height: 24),
                    LiquidSpringPillTrack(
                      itemCount: 3,
                      selectedIndex: 0,
                      height: 54,
                      pillWidth: 100,
                      pillHeight: 54,
                      liquidGlassEnabled: true,
                      bubblePhysicsEnabled: true,
                      pressScale: 1.04,
                      clampToTrackBounds: true,
                      softFluidPhysics: true,
                      onSelected: (_) {},
                      pillBuilder: (_, __) =>
                          const LiquidGlassPillSurface(pressProgress: 0.0),
                      itemBuilder: (_, idx, __) => Center(child: Text('$idx')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify neither bar clips its bubble vertically during motion.
      final trackStack = tester.widget<Stack>(
        find.descendant(
          of: find.byType(LiquidSpringPillTrack),
          matching: find.byType(Stack),
        ).first,
      );
      expect(trackStack.clipBehavior, Clip.none);
      expect(
        find.descendant(
          of: find.byType(LiquidSpringPillTrack),
          matching: find.byType(ClipRRect),
        ),
        findsNothing,
      );
      final bubbleStack = tester.widget<Stack>(
        find.descendant(
          of: find.byType(LiquidBubbleTabBar),
          matching: find.byType(Stack),
        ).first,
      );
      expect(bubbleStack.clipBehavior, Clip.none);

      // Drag past the left wall of LiquidSpringPillTrack and verify visible squash pinned to centerLeft.
      final trackCenter = tester.getCenter(find.byType(LiquidSpringPillTrack));
      final trackLeft = tester.getTopLeft(find.byType(LiquidSpringPillTrack)).dx;
      final gesture = await tester.startGesture(
        Offset(trackLeft + 48, trackCenter.dy),
      );
      await tester.pump(const Duration(milliseconds: 80));
      await gesture.moveTo(Offset(trackLeft - 60, trackCenter.dy));
      for (int i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      final squashedTransform = tester.widget<Transform>(
        find.descendant(
          of: find.byType(LiquidSpringPillTrack),
          matching: find.byType(Transform),
        ).first,
      );
      expect(squashedTransform.alignment, Alignment.centerLeft);
      final squashedScaleX = squashedTransform.transform.storage[0].abs();
      final squashedScaleY = squashedTransform.transform.storage[5].abs();
      expect(squashedScaleX, lessThan(0.88));
      expect(squashedScaleY, greaterThan(1.0));

      await gesture.up();
      await tester.pumpAndSettle();

      // Drag past the right wall of LiquidBubbleTabBar and verify alignment pins to centerRight.
      final barCenter = tester.getCenter(find.byType(LiquidBubbleTabBar));
      final barRight = tester.getTopRight(find.byType(LiquidBubbleTabBar)).dx;
      final barGesture = await tester.startGesture(
        Offset(barRight - 40, barCenter.dy),
      );
      await tester.pump(const Duration(milliseconds: 80));
      await barGesture.moveTo(Offset(barRight + 65, barCenter.dy));
      for (int i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      final barTransform = tester.widget<Transform>(
        find.descendant(
          of: find.byType(LiquidBubbleTabBar),
          matching: find.byType(Transform),
        ).first,
      );
      expect(barTransform.alignment, Alignment.centerRight);
      expect(barTransform.transform.storage[0].abs(), lessThan(0.88));

      await barGesture.up();
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'iOS floating popup bottom margin sits lower as a floating rounded card and grade inspection badge uses translucent unified style',
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final prefs = const UserProfilePrefs(liquidGlassEnabled: true);
      final grade = _grade(5, DateTime(2026, 12, 18));

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 844),
            padding: EdgeInsets.only(top: 47, bottom: 34),
            viewPadding: EdgeInsets.only(top: 47, bottom: 34),
          ),
          child: _wrapApp(
            prefs: prefs,
            child: Builder(
              builder: (ctx) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => showGradeInspectionModal(
                    ctx,
                    grade,
                    prefs: prefs,
                  ),
                  child: const Text('OpenGrade'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('OpenGrade'));
      await tester.pumpAndSettle();

      // Floating card sits 16px above screen bottom (down from 44px) on Face ID iPhone.
      final animPad = tester.widget<AnimatedPadding>(
        find
            .descendant(
              of: find.byType(FrostedBottomSheetSurface),
              matching: find.byType(AnimatedPadding),
            )
            .first,
      );
      expect(
        animPad.padding.resolve(TextDirection.ltr),
        const EdgeInsets.fromLTRB(12.0, 0.0, 12.0, 16.0),
      );

      // Grade badge uses unified translucent circle + subtle matching border + colored numeral.
      final modalElement = tester.element(find.byType(FrostedBottomSheetSurface));
      final expectedColor = OledTheme.gradeColor(grade.numericValue, prefs);
      final expectedFg = OledTheme.semanticForeground(
        expectedColor,
        Theme.of(modalElement).brightness,
      );
      final badgeTextWidget = tester.widget<Text>(
        find.descendant(
          of: find.byType(FrostedBottomSheetSurface),
          matching: find.text('5'),
        ),
      );
      expect(badgeTextWidget.style?.color, expectedFg);
      expect(badgeTextWidget.style?.color, isNot(Colors.white));

      final badgeContainer = tester
          .widgetList<Container>(
            find.descendant(
              of: find.byType(FrostedBottomSheetSurface),
              matching: find.byType(Container),
            ),
          )
          .firstWhere(
            (c) =>
                c.decoration is ShapeDecoration &&
                (c.decoration! as ShapeDecoration).shape is CircleBorder,
          );
      final decoration = badgeContainer.decoration! as ShapeDecoration;
      expect(decoration.color, expectedFg.withValues(alpha: 0.16));
      final circle = decoration.shape as CircleBorder;
      expect(circle.side.color, expectedFg.withValues(alpha: 0.45));
    },
  );

  testWidgets(
    'Android tap transitions apply elastic edge-squash on outer tabs and LiquidBubbleTabBar matches LiquidSpringPillTrack 1:1',
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {
      final prefs = const UserProfilePrefs(liquidGlassEnabled: true);

      // 1. Bottom nav bar (LiquidSpringPillTrack): tap 3 -> 0 (left outer edge).
      int navIndex = 3;
      late StateSetter setNavState;
      await tester.pumpWidget(
        _wrapApp(
          prefs: prefs,
          child: Scaffold(
            body: Center(
              child: SizedBox(
                width: 360,
                child: StatefulBuilder(
                  builder: (ctx, setState) {
                    setNavState = setState;
                    return LiquidSpringPillTrack(
                      itemCount: 4,
                      selectedIndex: navIndex,
                      height: 62,
                      pillHeight: 56,
                      pillWidth: 82,
                      clampToTrackBounds: true,
                      softFluidPhysics: true,
                      liquidGlassEnabled: true,
                      bubblePhysicsEnabled: true,
                      onSelected: (i) => setNavState(() => navIndex = i),
                      pillBuilder: (_, _) => const SizedBox.expand(),
                      itemBuilder: (_, i, _) => Center(child: Text('Tab$i')),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Tab0'));
      double minLeftScaleX = 1.0;
      double maxLeftScaleY = 1.0;
      bool sawLeftPin = false;
      for (int i = 0; i < 45; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final t = tester.widget<Transform>(
          find
              .descendant(
                of: find.byType(LiquidSpringPillTrack),
                matching: find.byType(Transform),
              )
              .first,
        );
        if (t.alignment == Alignment.centerLeft) {
          sawLeftPin = true;
          final sx = t.transform.storage[0].abs();
          final sy = t.transform.storage[5].abs();
          if (sx < minLeftScaleX) minLeftScaleX = sx;
          if (sy > maxLeftScaleY) maxLeftScaleY = sy;
        }
      }
      expect(sawLeftPin, isTrue);
      expect(minLeftScaleX, lessThan(0.90));
      expect(maxLeftScaleY, greaterThan(1.02));
      await tester.pumpAndSettle();

      // 2. Top segmented bar (LiquidBubbleTabBar): tap 0 -> 3 (right outer edge).
      int segIndex = 0;
      late StateSetter setSegState;
      await tester.pumpWidget(
        _wrapApp(
          prefs: prefs,
          child: Scaffold(
            body: Center(
              child: SizedBox(
                width: 360,
                child: StatefulBuilder(
                  builder: (ctx, setState) {
                    setSegState = setState;
                    return LiquidBubbleTabBar(
                      selectedIndex: segIndex,
                      liquidGlassEnabled: true,
                      bubblePhysicsEnabled: true,
                      onSelected: (i) => setSegState(() => segIndex = i),
                      items: const [
                        LiquidBubbleTabItem(label: 'Összes'),
                        LiquidBubbleTabItem(label: 'Jegyek'),
                        LiquidBubbleTabItem(label: 'Házik'),
                        LiquidBubbleTabItem(label: 'Számonkérések'),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Outer Container and inner Stack must keep Clip.none.
      final outerContainer = tester.widget<Container>(
        find
            .descendant(
              of: find.byType(LiquidBubbleTabBar),
              matching: find.byType(Container),
            )
            .first,
      );
      expect(outerContainer.clipBehavior, Clip.none);
      final innerStack = tester.widget<Stack>(
        find
            .descendant(
              of: find.byType(LiquidBubbleTabBar),
              matching: find.byType(Stack),
            )
            .first,
      );
      expect(innerStack.clipBehavior, Clip.none);

      await tester.tap(find.text('Számonkérések'));
      double minRightScaleX = 1.0;
      double maxRightScaleY = 1.0;
      bool sawRightPin = false;
      for (int i = 0; i < 45; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final t = tester.widget<Transform>(
          find
              .descendant(
                of: find.byType(LiquidBubbleTabBar),
                matching: find.byType(Transform),
              )
              .first,
        );
        if (t.alignment == Alignment.centerRight) {
          sawRightPin = true;
          final sx = t.transform.storage[0].abs();
          final sy = t.transform.storage[5].abs();
          if (sx < minRightScaleX) minRightScaleX = sx;
          if (sy > maxRightScaleY) maxRightScaleY = sy;
        }
      }
      expect(sawRightPin, isTrue);
      expect(minRightScaleX, lessThan(0.90));
      expect(maxRightScaleY, greaterThan(1.02));
      await tester.pumpAndSettle();

      final settledTransform = tester.widget<Transform>(
        find
            .descendant(
              of: find.byType(LiquidBubbleTabBar),
              matching: find.byType(Transform),
            )
            .first,
      );
      expect(settledTransform.transform.storage[0].abs(), closeTo(1.0, 0.005));
      expect(settledTransform.transform.storage[5].abs(), closeTo(1.0, 0.005));
    },
  );
}
