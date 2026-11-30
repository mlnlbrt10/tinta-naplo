import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:tinta_naplo/providers/app_providers.dart';
import 'package:tinta_naplo/screens/grades_screen.dart';
import 'package:tinta_naplo/screens/more_screen.dart';
import 'package:tinta_naplo/screens/school_year_schedule_screen.dart';
import 'package:tinta_naplo/services/menetrend_service.dart';
import 'package:tinta_naplo/services/school_year_schedule_service.dart';
import 'package:tinta_naplo/services/token_storage_service.dart';
import 'package:tinta_naplo/theme/oled_theme.dart';
import 'package:tinta_naplo/widgets/animation_helpers.dart';
import 'package:tinta_naplo/widgets/glass_card.dart';
import 'package:tinta_naplo/widgets/tinta_pull_to_refresh.dart';

StoredSession _session() => StoredSession(
      accessToken: 'acc',
      refreshToken: 'ref',
      idToken: 'id',
      instituteCode: 'klik-redesign',
      userName: 'tesztdiak',
      expiresAt: DateTime.now().add(const Duration(hours: 2)),
    );

Grade _makeGrade({
  required String uid,
  required String subjectName,
  required int value,
}) {
  final iso = DateTime(2026, 11, 20, 10, 0).toUtc().toIso8601String();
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

Widget _wrapWithProviders({
  required UserProfilePrefs prefs,
  required Widget home,
  SettingsProvider? settingsOut,
}) {
  final settings = settingsOut ?? SettingsProvider(initialPrefs: prefs);
  if (settingsOut == null) addTearDown(settings.dispose);
  final themeProvider = ThemeProvider(settings);
  addTearDown(themeProvider.dispose);
  final commute = CommuteProvider(
    settings,
    menetrendService: MenetrendService(),
  );
  addTearDown(commute.dispose);
  return AppProvidersScope(
    settings: settings,
    theme: themeProvider,
    commute: commute,
    child: MaterialApp(
      theme: OledTheme.buildTheme(prefs: prefs),
      home: home,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  group('Task 1: Complete Real Liquid Glass Shader Removal', () {
    test('UserProfilePrefs omits realLiquidGlassEnabled from JSON and tolerates legacy keys', () {
      const prefs = UserProfilePrefs(liquidGlassEnabled: true);
      final encoded = prefs.toJson();
      expect(encoded.containsKey('realLiquidGlassEnabled'), isFalse);

      final parsed = UserProfilePrefs.fromJson({
        ...encoded,
        'realLiquidGlassEnabled': true,
      });
      expect(parsed.liquidGlassEnabled, isTrue);
    });

    testWidgets('Appearance settings no longer displays Valódi Liquid Glass (Shader) toggle or preview', (tester) async {
      const prefs = UserProfilePrefs(liquidGlassEnabled: true);
      await tester.pumpWidget(
        _wrapWithProviders(
          prefs: prefs,
          home: Scaffold(
            body: MoreScreen(
              session: _session(),
              student: null,
              prefs: prefs,
              onPrefsChanged: (_) {},
              onLogout: () {},
              settingsOnly: true,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('Megjelenés és témák'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Valódi Liquid Glass (Shader)'), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('appearance-real-liquid-glass-switch')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('real-liquid-glass-preview')),
        findsNothing,
      );
    });
  });

  group('Task 2: Grades Horizontal Swipe Without Outer Container Bounce', () {
    testWidgets('Horizontal swipe on GradesScreen switches sort tabs while keeping outer container dx locked at 0', (tester) async {
      const prefs = UserProfilePrefs(liquidGlassEnabled: true);
      final grades = [
        _makeGrade(uid: 'g-alg', subjectName: 'Algebra', value: 5),
        _makeGrade(uid: 'g-bio', subjectName: 'Biológia', value: 2),
      ];

      await tester.pumpWidget(
        _wrapWithProviders(
          prefs: prefs,
          home: Scaffold(
            body: GradesScreen(
              allGrades: grades,
              prefs: prefs,
              onPrefsChanged: (_) {},
              onRefresh: () async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final topHeaderCard = find.byKey(const ValueKey('grades-top'));
      final swipeArea = find.byKey(const ValueKey<String>('grades-subtab-swipe'));
      final initialDx = tester.getTopLeft(topHeaderCard).dx;

      // Start horizontal drag left and verify outer header never shifts horizontally
      final center = tester.getCenter(swipeArea);
      final gesture = await tester.startGesture(center);
      for (int i = 0; i < 6; i++) {
        await gesture.moveBy(const Offset(-26, 0));
        await tester.pump(const Duration(milliseconds: 16));
        expect(
          tester.getTopLeft(topHeaderCard).dx,
          closeTo(initialDx, 0.01),
          reason: 'Outer Grades container shifted horizontally during drag',
        );
      }
      await gesture.up();
      await tester.pumpAndSettle();

      expect(
        tester.widget<HorizontalSubTabSwipeDetector>(swipeArea).currentIndex,
        1,
      );
      expect(
        tester.getTopLeft(find.text('Biológia')).dy,
        lessThan(tester.getTopLeft(find.text('Algebra')).dy),
      );

      // Drag past left edge from A-Z (after swiping back) produces zero horizontal drift
      await tester.drag(swipeArea, const Offset(180, 0));
      await tester.pumpAndSettle();
      expect(
        tester.widget<HorizontalSubTabSwipeDetector>(swipeArea).currentIndex,
        0,
      );
      final edgeGesture = await tester.startGesture(center);
      await edgeGesture.moveBy(const Offset(120, 0));
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.getTopLeft(topHeaderCard).dx, closeTo(initialDx, 0.01));
      await edgeGesture.up();
      await tester.pumpAndSettle();
      expect(
        tester.widget<HorizontalSubTabSwipeDetector>(swipeArea).currentIndex,
        0,
      );
    });
  });

  group('Task 3: 120Hz Selective Rebuilds & Zero Per-Card BackdropFilter', () {
    testWidgets('ProviderSelector skips unrelated SettingsProvider notifications', (tester) async {
      final settings = SettingsProvider(
        initialPrefs: const UserProfilePrefs(liquidGlassEnabled: true),
      );
      addTearDown(settings.dispose);

      final gradeA = _makeGrade(uid: 'ga', subjectName: 'Matematika', value: 5);
      final gradeB = _makeGrade(uid: 'gb', subjectName: 'Fizika', value: 4);
      await settings.resetGradeGlowBaseline(previewGrades: [gradeA, gradeB]);

      int prefsBuilds = 0;
      int gradeABuilds = 0;
      int gradeBBuilds = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Column(
            children: [
              ProviderSelector<SettingsProvider, UserProfilePrefs>(
                listenable: settings,
                selector: (s) => s.prefs,
                builder: (_, __, ___) {
                  prefsBuilds++;
                  return const SizedBox.shrink();
                },
              ),
              ProviderSelector<SettingsProvider, bool>(
                listenable: settings,
                selector: (s) => s.isGradeGlowing(gradeA),
                builder: (_, glowing, ___) {
                  gradeABuilds++;
                  return Text('A:$glowing');
                },
              ),
              ProviderSelector<SettingsProvider, bool>(
                listenable: settings,
                selector: (s) => s.isGradeGlowing(gradeB),
                builder: (_, glowing, ___) {
                  gradeBBuilds++;
                  return Text('B:$glowing');
                },
              ),
            ],
          ),
        ),
      );

      expect(prefsBuilds, 1);
      expect(gradeABuilds, 1);
      expect(gradeBBuilds, 1);

      // Dismissing gradeA glow must rebuild ONLY gradeA's selector!
      settings.dismissGradeGlow(gradeA);
      await tester.pump();
      expect(prefsBuilds, 1);
      expect(gradeABuilds, 2);
      expect(gradeBBuilds, 1);
    });

    testWidgets('SoftGlassCard renders zero BackdropFilter inside scrolling lists', (tester) async {
      const prefs = UserProfilePrefs(liquidGlassEnabled: true);
      await tester.pumpWidget(
        _wrapWithProviders(
          prefs: prefs,
          home: Scaffold(
            body: ListView.builder(
              itemCount: 8,
              itemBuilder: (_, idx) => SoftGlassCard(
                prefs: prefs,
                padding: const EdgeInsets.all(14),
                child: Text('Kártya $idx'),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(SoftGlassCard), findsAtLeastNWidgets(4));
      expect(find.byType(BackdropFilter), findsNothing);
    });
  });

  group('Tasks 4 & 5: Tanév rendje Full-Viewport Pull-to-Refresh & UI Redesign', () {
    for (final entry in <String, UserProfilePrefs>{
      'OLED dark': const UserProfilePrefs(
        themeStyle: AppThemeStyle.oledPureBlack,
        liquidGlassEnabled: false,
      ),
      'Light': const UserProfilePrefs(
        themeStyle: AppThemeStyle.light,
        liquidGlassEnabled: false,
      ),
      'Liquid Glass': const UserProfilePrefs(
        themeStyle: AppThemeStyle.oledPureBlack,
        liquidGlassEnabled: true,
      ),
    }.entries) {
      testWidgets(
        'Renders full-viewport ClampingScrollPhysics RefreshIndicator, hero countdown, semester grouping, date pills & status badges (${entry.key})',
        (tester) async {
          tester.view.physicalSize = const Size(412, 915);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final service = SchoolYearScheduleService(
            httpClient: MockClient((_) async => http.Response('err', 500)),
            nowProvider: () => DateTime(2026, 11, 20),
          );

          await tester.pumpWidget(
            _wrapWithProviders(
              prefs: entry.value,
              home: SchoolYearScheduleScreen(
                student: null,
                instituteCode: 'klik-tanev-${entry.key}',
                prefs: entry.value,
                scheduleService: service,
                clock: () => DateTime(2026, 11, 20),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Full-viewport custom TintaPullToRefresh with deliberate threshold & Home-matching bouncy overscroll physics
          expect(find.byType(NestedScrollView), findsNothing);
          expect(find.byType(ElasticOverscrollStretchWrapper), findsOneWidget);
          expect(find.byType(RefreshIndicator), findsNothing);

          final refreshFinder = find.byKey(
            const ValueKey<String>('school-year-refresh-indicator'),
          );
          expect(refreshFinder, findsOneWidget);
          final refreshWidget =
              tester.widget<TintaPullToRefresh>(refreshFinder);
          expect(refreshWidget.displacement, greaterThanOrEqualTo(64.0));
          expect(refreshWidget.triggerOnEdgeOnly, isTrue);

          final scrollFinder = find.byKey(
            const ValueKey<String>('school-year-scroll-view'),
          );
          final scrollWidget = tester.widget<CustomScrollView>(scrollFinder);
          expect(scrollWidget.physics, isA<AlwaysScrollableScrollPhysics>());
          expect(
            (scrollWidget.physics as AlwaysScrollableScrollPhysics).parent,
            isA<BouncingScrollPhysics>(),
          );

          // Full-viewport check: RefreshIndicator height covers the entire body below AppBar
          final appBarRect = tester.getRect(find.byType(AppBar));
          final refreshRect = tester.getRect(refreshFinder);
          expect(refreshRect.height, greaterThan(400));
          expect(refreshRect.top, greaterThanOrEqualTo(appBarRect.bottom - 1.0));

          // Task 5: Hero countdown card, semester progress, filters, chronological sections & badges
          expect(
            find.byKey(const ValueKey<String>('school-year-hero-card')),
            findsOneWidget,
          );
          expect(find.text('Következő szünet'), findsOneWidget);
          expect(find.textContaining('I. félév haladása'), findsOneWidget);
          expect(find.byType(LinearProgressIndicator), findsOneWidget);

          expect(find.text('Összes'), findsOneWidget);
          expect(find.text('Szünetek'), findsOneWidget);
          expect(find.text('Időszakok / Vizsgák'), findsOneWidget);

          expect(find.text('I. félév'), findsOneWidget);
          // Past events are collapsed by default under "Elmúlt események (N)"
          final pastToggle = find.byKey(
            const ValueKey<String>('school-year-past-events-toggle'),
          );
          expect(pastToggle, findsOneWidget);
          expect(find.textContaining('Elmúlt események ('), findsOneWidget);
          // Expand past events to verify Elmúlt badges appear cleanly
          await tester.tap(pastToggle);
          await tester.pumpAndSettle();
          expect(find.text('Elmúlt'), findsWidgets);
          // Collapse again so upcoming cards stay front and center
          await tester.tap(pastToggle);
          await tester.pumpAndSettle();
          final scrollable = find
              .descendant(of: scrollFinder, matching: find.byType(Scrollable))
              .first;
          await tester.scrollUntilVisible(
            find.text('Közelgő').first,
            240,
            scrollable: scrollable,
          );
          expect(find.text('Közelgő'), findsWidgets);
          await tester.fling(scrollFinder, const Offset(0, 600), 1800);
          await tester.pumpAndSettle();

          // Filter to Szünetek cleanly
          await tester.tap(
            find.byKey(const ValueKey<String>('school-year-filter-breaks')),
          );
          await tester.pumpAndSettle();
          expect(find.textContaining('Téli szünet'), findsWidgets);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('Ongoing break displays Aktuális badge in hero card and timeline card', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final service = SchoolYearScheduleService(
        httpClient: MockClient((_) async => http.Response('err', 500)),
        nowProvider: () => DateTime(2026, 12, 24),
      );
      const prefs = UserProfilePrefs();

      await tester.pumpWidget(
        _wrapWithProviders(
          prefs: prefs,
          home: SchoolYearScheduleScreen(
            student: null,
            instituteCode: 'klik-active-break',
            prefs: prefs,
            scheduleService: service,
            clock: () => DateTime(2026, 12, 24),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Aktuális időszak'), findsOneWidget);
      final scrollFinder = find.byKey(
        const ValueKey<String>('school-year-scroll-view'),
      );
      final scrollable = find
          .descendant(of: scrollFinder, matching: find.byType(Scrollable))
          .first;
      await tester.scrollUntilVisible(
        find.text('Aktuális'),
        240,
        scrollable: scrollable,
      );
      expect(find.text('Aktuális'), findsAtLeastNWidgets(1));
    });
  });
}
