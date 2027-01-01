import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tinta_naplo/providers/app_providers.dart';
import 'package:tinta_naplo/screens/grades_screen.dart';
import 'package:tinta_naplo/screens/home_screen.dart';
import 'package:tinta_naplo/screens/timetable_screen.dart';
import 'package:tinta_naplo/services/kreta_client.dart';
import 'package:tinta_naplo/services/token_storage_service.dart';
import 'package:tinta_naplo/theme/oled_theme.dart';
import 'package:tinta_naplo/widgets/animation_helpers.dart';
import 'package:tinta_naplo/widgets/frosted_inspection_modal.dart';
import 'package:tinta_naplo/widgets/grade_streak_widgets.dart';
import 'package:tinta_naplo/widgets/native_ios_glass.dart';
import 'package:tinta_naplo/widgets/tinta_error_state.dart';
import 'package:tinta_naplo/widgets/tinta_liquid_glass.dart';

StoredSession _fakeSession() => StoredSession(
      accessToken: 'test_access',
      refreshToken: 'test_refresh',
      idToken: 'test_id',
      instituteCode: 'demo',
      userName: 'demo_user',
      expiresAt: DateTime.now().add(const Duration(hours: 1)),
    );

Grade _makeGrade({
  required String uid,
  required String subjectName,
  required int value,
  DateTime? recordedAt,
}) {
  final iso = (recordedAt ?? DateTime(2026, 10, 12, 10, 0))
      .toUtc()
      .toIso8601String();
  return Grade.fromJson({
    'Uid': uid,
    'RogzitesDatuma': iso,
    'KeszitesDatuma': iso,
    'LattamozasDatuma': iso,
    'Tantargy': {
      'Uid': 'subj_$subjectName',
      'Nev': subjectName,
      'Kategoria': {'Uid': 'cat_1', 'Nev': 'Alap', 'Leiras': 'Alap'},
      'SortIndex': 0,
    },
    'Tema': 'Dolgozat',
    'Tipus': {
      'Uid': 'type_1',
      'Nev': 'evkozi_jegy_ertekeles',
      'Leiras': 'Évközi jegy/értékelés',
    },
    'Mod': {
      'Uid': 'mode_1',
      'Nev': 'dolgozat',
      'Leiras': 'Írásbeli dolgozat',
    },
    'ErtekFajta': {
      'Uid': 'vt_1',
      'Nev': 'Osztalyzat',
      'Leiras': 'Osztályzat',
    },
    'ErtekeloTanarNeve': 'Kovács Tanárnő',
    'SzamErtek': value,
    'SzovegesErtek': '$value',
    'SzovegesErtekelesRovidNev': '$value',
    'SulySzazalekErteke': 100,
    'SortIndex': 0,
  });
}

class _FailingTimetableClient extends KretaClient {
  @override
  Future<List<Lesson>> fetchTimetableForRange(
    StoredSession session, {
    required DateTime from,
    required DateTime to,
  }) async {
    throw const SocketException('Failed host lookup');
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    TintaLiquidGlassManager.resetForTesting();
    TintaLiquidGlassManager.isShaderFilterSupportedOverride = false;
    UserProfilePrefs.syncActiveGlobals(const UserProfilePrefs());
  });

  group('Fix 1: Material 3 Main Bottom Navigation Bar Liquid Glass physics & bounds', () {
    testWidgets(
      'Main bottom nav enables bubble physics in M3 mode when toggle is ON, uses ClipRRect, and strictly clamps pill inside track bounds',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final prefs = const UserProfilePrefs(
          liquidGlassEnabled: false,
        )
            .withLiquidGlassBubblePhysicsEnabled(true)
            .withExtra('demoModeEnabled', true);
        UserProfilePrefs.syncActiveGlobals(prefs);
        final settings = SettingsProvider(initialPrefs: prefs);
        addTearDown(settings.dispose);
        final theme = ThemeProvider(settings);
        addTearDown(theme.dispose);
        final commute = CommuteProvider(settings);
        addTearDown(commute.dispose);

        await tester.pumpWidget(
          AppProvidersScope(
            settings: settings,
            theme: theme,
            commute: commute,
            child: MaterialApp(
              theme: OledTheme.buildTheme(prefs: prefs),
              home: HomeScreen(
                initialSession: _fakeSession(),
                kretaClient: KretaClient(),
                prefs: prefs,
                onPrefsChanged: settings.updatePrefs,
                onLogout: () async {},
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 350));

        final navShell = find.byKey(
          const ValueKey<String>('floating-bottom-nav-glass'),
        );
        expect(navShell, findsOneWidget);

        final trackFinder = find.descendant(
          of: navShell,
          matching: find.byType(LiquidSpringPillTrack),
        );
        expect(trackFinder, findsOneWidget);
        final track = tester.widget<LiquidSpringPillTrack>(trackFinder);
        expect(track.bubblePhysicsEnabled, isTrue);
        expect(track.clampToTrackBounds, isTrue);
        expect(track.softFluidPhysics, isTrue);
        expect(track.clipBorderRadius, isNotNull);
        expect(
          find.descendant(of: trackFinder, matching: find.byType(ClipRRect)),
          findsAtLeastNWidgets(1),
        );

        final trackSize = tester.getSize(trackFinder);
        final pillFinder = find.descendant(
          of: trackFinder,
          matching: find.byWidgetPredicate(
            (w) => w is Positioned && w.width != null && w.height != null,
          ),
        );

        // Drag far past the left edge and vertically outside the track:
        // pill left & top must remain strictly clamped inside track bounds.
        final startCenter = tester.getCenter(trackFinder);
        final gesture = await tester.startGesture(startCenter);
        await tester.pump(const Duration(milliseconds: 110));
        await gesture.moveBy(const Offset(-280, -80));
        await tester.pump(const Duration(milliseconds: 64));

        var pill = tester.widget<Positioned>(pillFinder);
        expect(pill.left!, greaterThanOrEqualTo(0.0));
        expect(pill.left! + pill.width!, lessThanOrEqualTo(trackSize.width + 0.01));
        expect(pill.top!, greaterThanOrEqualTo(0.0));
        expect(pill.top! + pill.height!, lessThanOrEqualTo(trackSize.height + 0.01));

        // Drag far past the right edge and downward: still strictly clamped.
        await gesture.moveBy(const Offset(560, 140));
        await tester.pump(const Duration(milliseconds: 64));

        pill = tester.widget<Positioned>(pillFinder);
        expect(pill.left!, greaterThanOrEqualTo(0.0));
        expect(pill.left! + pill.width!, lessThanOrEqualTo(trackSize.width + 0.01));
        expect(pill.top!, greaterThanOrEqualTo(0.0));
        expect(pill.top! + pill.height!, lessThanOrEqualTo(trackSize.height + 0.01));

        await gesture.up();
        await tester.pump(const Duration(milliseconds: 450));
      },
    );
  });

  group('Fix 2: iOS Sub-tab Navigation Bar consistent font size & proportional layout', () {
    testWidgets(
      'NativeIosGlassSegmentedBar gives proportional space to Számonkérések and keeps uniform font size across all tabs',
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      (tester) async {
        NativeIosLiquidGlassSurface.useNativeIosPlatformViewOverride = false;
        addTearDown(() {
          NativeIosLiquidGlassSurface.useNativeIosPlatformViewOverride = null;
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(useMaterial3: true),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 366,
                  child: NativeIosGlassSegmentedBar(
                    selectedIndex: 0,
                    onSelected: (_) {},
                    height: 44.0,
                    fontSize: 13.0,
                    items: const [
                      NativeIosGlassSegmentItem(label: 'Összes'),
                      NativeIosGlassSegmentItem(label: 'Jegyek'),
                      NativeIosGlassSegmentItem(label: 'Házik'),
                      NativeIosGlassSegmentItem(label: 'Számonkérések'),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final labels = ['Összes', 'Jegyek', 'Házik', 'Számonkérések'];
        for (final label in labels) {
          final textWidget = tester.widget<Text>(find.text(label));
          expect(textWidget.style?.fontSize, equals(13.0));
        }

        // All 4 segments must receive equal slot widths (no jumping/clipping) and not use FittedBox shrinking.
        final hazikParentW = tester.getSize(find.ancestor(of: find.text('Házik'), matching: find.byType(InkWell))).width;
        final examParentW = tester.getSize(find.ancestor(of: find.text('Számonkérések'), matching: find.byType(InkWell))).width;
        expect(examParentW, closeTo(hazikParentW, 1.0));
        expect(
          find.descendant(
            of: find.byType(NativeIosGlassSegmentedBar),
            matching: find.byType(FittedBox),
          ),
          findsNothing,
        );

        // Native Swift file uses pure UIKit UISegmentedControl with equal
        // segment widths and unified font sizing.
        final swiftSrc = File(
          'ios/Runner/NativeIosGlassSegmentedBar.swift',
        ).readAsStringSync();
        expect(swiftSrc, contains('UISegmentedControl'));
        expect(swiftSrc, contains('apportionsSegmentWidthsByContent = false'));
        expect(swiftSrc, contains('resolveSegmentFontSize'));
        expect(swiftSrc, isNot(contains('InlineSubTabBar')));
        expect(swiftSrc, isNot(contains('ScrollView')));
      },
    );
  });

  group('Fix 3: Grades sorting labels & modern average calculator pill button', () {
    testWidgets(
      'GradesScreen displays A-Z, Legrosszabb, Legjobb, has zero FAB, and toggles simulator via header pill button',
      (tester) async {
        tester.view.physicalSize = const Size(412, 860);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const prefs = UserProfilePrefs();
        final grades = [
          _makeGrade(uid: 'g1', subjectName: 'Biológia', value: 5),
          _makeGrade(uid: 'g2', subjectName: 'Fizika', value: 2),
        ];

        await tester.pumpWidget(
          MaterialApp(
            theme: OledTheme.buildTheme(prefs: prefs),
            home: GradesScreen(
              allGrades: grades,
              prefs: prefs,
              onPrefsChanged: (_) {},
              onRefresh: () async {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('A-Z'), findsOneWidget);
        expect(find.text('Legrosszabb'), findsOneWidget);
        expect(find.text('Legjobb'), findsOneWidget);
        expect(find.text('Átlag ↑ (Javítandó)'), findsNothing);
        expect(find.text('Átlag ↓ (Legjobb)'), findsNothing);

        expect(find.byType(FloatingActionButton), findsNothing);
        final calcBtn = find.byKey(
          const ValueKey<String>('grades-average-calculator-btn'),
        );
        expect(calcBtn, findsOneWidget);
        expect(find.byTooltip('Átlagszámoló'), findsOneWidget);

        // Toggle simulator panel open and closed
        expect(find.text('Átlagszámoló (Összesített)'), findsNothing);
        await tester.tap(calcBtn);
        await tester.pumpAndSettle();
        expect(find.text('Átlagszámoló (Több tantárgyas)'), findsOneWidget);

        await tester.tap(calcBtn);
        await tester.pumpAndSettle();
        expect(find.text('Átlagszámoló (Összesített)'), findsNothing);
      },
    );
  });

  group('Fix 4: Loading glitch smooth reveal (AnimatedSize + FadeTransition)', () {
    testWidgets(
      'SmoothDynamicReveal animates height and opacity smoothly without abrupt jump',
      (tester) async {
        var visible = false;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  return Column(
                    children: [
                      SmoothDynamicReveal(
                        key: const ValueKey<String>('test-reveal'),
                        visible: visible,
                        child: const SizedBox(
                          key: ValueKey<String>('revealed-card'),
                          height: 80,
                          width: double.infinity,
                          child: Text('Igazolatlan hiányzás'),
                        ),
                      ),
                      const SizedBox(
                        key: ValueKey<String>('below-content'),
                        height: 60,
                        child: Text('Below'),
                      ),
                      TextButton(
                        onPressed: () => setState(() => visible = !visible),
                        child: const Text('Toggle'),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );

        final initialBelowY =
            tester.getTopLeft(find.byKey(const ValueKey<String>('below-content'))).dy;
        expect(initialBelowY, closeTo(0.0, 0.5));
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('test-reveal')),
            matching: find.byType(AnimatedSize),
          ),
          findsOneWidget,
        );

        await tester.tap(find.text('Toggle'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Mid-animation: height is smoothly between 0 and 80, FadeTransition is active
        final midBelowY =
            tester.getTopLeft(find.byKey(const ValueKey<String>('below-content'))).dy;
        expect(midBelowY, greaterThan(5.0));
        expect(midBelowY, lessThan(78.0));
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('test-reveal')),
            matching: find.byType(FadeTransition),
          ),
          findsAtLeastNWidgets(1),
        );

        await tester.pumpAndSettle();
        final finalBelowY =
            tester.getTopLeft(find.byKey(const ValueKey<String>('below-content'))).dy;
        expect(finalBelowY, closeTo(80.0, 0.5));
      },
    );
  });

  group('Fix 5: Grade Streak Popup title', () {
    testWidgets(
      'GradeStreakHeaderPill tooltip and breakdown sheet title read simply "Jegy széria"',
      (tester) async {
        const prefs = UserProfilePrefs();
        final grades = [
          _makeGrade(uid: 'g1', subjectName: 'Matematika', value: 5),
          _makeGrade(uid: 'g2', subjectName: 'Fizika', value: 5),
        ];

        await tester.pumpWidget(
          MaterialApp(
            theme: OledTheme.buildTheme(prefs: prefs),
            home: Scaffold(
              body: Center(
                child: GradeStreakHeaderPill(
                  allGrades: grades,
                  omissions: const <Omission>[],
                  prefs: prefs,
                  accountKey: 'acct_1',
                  headerMode: true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byTooltip('Jegy széria'), findsOneWidget);
        expect(find.byTooltip('Jegy Széria & Szériamentő'), findsNothing);

        await tester.tap(
          find.byKey(const ValueKey<String>('grade-streak-header-pill')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Jegy széria'), findsOneWidget);
        expect(find.text('Jegy Széria & Szériamentő'), findsNothing);
      },
    );
  });

  group('Fix 6: Timetable error card, Scholarship alignment, and iOS grade details popup', () {
    testWidgets(
      'Timetable error card stays compact and does not stretch to the bottom of the screen',
      (tester) async {
        tester.view.physicalSize = const Size(412, 860);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const prefs = UserProfilePrefs();
        await tester.pumpWidget(
          MaterialApp(
            theme: OledTheme.buildTheme(prefs: prefs),
            home: Scaffold(
              body: TimetableScreen(
                session: _fakeSession(),
                kretaClient: _FailingTimetableClient(),
                initialTodaysLessons: const <Lesson>[],
                homeworks: const <Homework>[],
                tests: const <Test>[],
                omissions: const <Omission>[],
                prefs: prefs,
                onPrefsChanged: (_) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final errorFinder = find.byType(TintaErrorState);
        expect(errorFinder, findsOneWidget);
        final errorRect = tester.getRect(errorFinder);
        expect(errorRect.height, lessThan(260.0));
        expect(errorRect.bottom, lessThan(500.0));
      },
    );

    testWidgets(
      'Scholarship calculator aligns ÖSZTÖNDÍJ block flush right symmetrically with ÁTLAG',
      (tester) async {
        tester.view.physicalSize = const Size(412, 860);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const prefs = UserProfilePrefs();
        final grades = [
          _makeGrade(uid: 'g1', subjectName: 'Matematika', value: 4),
          _makeGrade(uid: 'g2', subjectName: 'Fizika', value: 4),
        ];

        await tester.pumpWidget(
          MaterialApp(
            theme: OledTheme.buildTheme(prefs: prefs),
            home: GradesScreen(
              allGrades: grades,
              prefs: prefs,
              onPrefsChanged: (_) {},
              onRefresh: () async {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Összesített átlag'));
        await tester.pumpAndSettle();

        final cardFinder = find.byKey(const ValueKey<String>('hero-vocational'));
        expect(cardFinder, findsOneWidget);
        final cardRect = tester.getRect(cardFinder);
        final atlagRect = tester.getRect(find.text('ÁTLAG'));
        final osztondijRect = tester.getRect(find.text('ÖSZTÖNDÍJ'));

        final leftMargin = atlagRect.left - cardRect.left;
        final rightMargin = cardRect.right - osztondijRect.right;
        expect(rightMargin, closeTo(leftMargin, 2.0));
        expect(osztondijRect.top, closeTo(atlagRect.top, 2.0));
      },
    );

    testWidgets(
      'iOS grade details popup anchors flush to screen bottom with safe area padding inside',
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const prefs = UserProfilePrefs(liquidGlassEnabled: true);
        final grade = _makeGrade(uid: 'g1', subjectName: 'Matematika', value: 5);

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 844),
              padding: EdgeInsets.only(top: 47, bottom: 34),
              viewPadding: EdgeInsets.only(top: 47, bottom: 34),
            ),
            child: MaterialApp(
              theme: OledTheme.buildTheme(prefs: prefs),
              home: Scaffold(
                body: Builder(
                  builder: (context) => Center(
                    child: ElevatedButton(
                      onPressed: () => showGradeInspectionModal(
                        context,
                        grade,
                        prefs: prefs,
                      ),
                      child: const Text('Open Grade'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open Grade'));
        await tester.pumpAndSettle();

        final surfaceFinder = find.byType(FrostedBottomSheetSurface);
        expect(surfaceFinder, findsOneWidget);
        final surfaceRect = tester.getRect(surfaceFinder);
        expect(surfaceRect.bottom, closeTo(844.0, 0.5));
        expect(surfaceRect.left, closeTo(0.0, 0.5));
        expect(surfaceRect.right, closeTo(390.0, 0.5));

        final dateRowRect = tester.getRect(find.text('Dátum'));
        expect(844.0 - dateRowRect.bottom, greaterThanOrEqualTo(34.0));
      },
    );
  });
}
