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
import 'package:tinta_naplo/widgets/bug_report_sheet.dart';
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
      expect(swiftSrc, isNot(contains('UISegmentedControl')));
      expect(swiftSrc, isNot(contains('InlineSubTabBar')));
      expect(swiftSrc, contains('GlassEffectContainer'));
      expect(swiftSrc, contains('.glassEffect(.regular.interactive(), in: .capsule)'));
      expect(swiftSrc, contains('.glassEffect(.clear.interactive(), in: .capsule)'));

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
}
