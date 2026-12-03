import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:tinta_naplo/providers/app_providers.dart';
import 'package:tinta_naplo/screens/developer_options_screen.dart';
import 'package:tinta_naplo/screens/more_screen.dart';
import 'package:tinta_naplo/services/kreta_client.dart';
import 'package:tinta_naplo/services/kreta_notification_service.dart';
import 'package:tinta_naplo/services/token_storage_service.dart';
import 'package:tinta_naplo/utils/mommy_helper.dart';
import 'package:tinta_naplo/widgets/christmas_snowfall_overlay.dart';
import 'package:tinta_naplo/widgets/grade_charts.dart';
import 'package:tinta_naplo/widgets/home_summary_card_stack.dart';

Grade _makeGrade({
  required String uid,
  required int value,
  required DateTime date,
  int weight = 100,
  String subjectName = 'Matematika',
}) {
  return Grade(
    uid: uid,
    recordDate: date,
    creationDate: date,
    subject: Subject(
      uid: 'subj-$subjectName',
      name: subjectName,
      category: NameUidDesc(uid: 'cat', name: 'cat', description: 'cat'),
      sortIndex: 0,
    ),
    classGroup: UidObj(uid: 'cg-1'),
    topic: 'Dolgozat',
    type: NameUidDesc(uid: 't', name: 'Evkozi', description: 'Évközi'),
    mode: NameUidDesc(uid: 'm', name: 'Irasbeli', description: 'Írásbeli'),
    strValue: '$value',
    shortStrValue: '$value',
    numericValue: value,
    weightPercentage: weight,
    teacher: 'Teszt Tanár',
    valueType: NameUidDesc(uid: 'vt', name: 'Szamjegy', description: 'Számjegy'),
    sortIndex: 0,
  );
}

Omission _makeOmission({
  required String uid,
  required String subjectUid,
  required String subjectName,
  required DateTime date,
}) {
  return Omission(
    uid: uid,
    date: date,
    createdAt: date,
    subject: Subject(
      uid: subjectUid,
      name: subjectName,
      category: NameUidDesc(uid: 'cat', name: 'cat', description: 'cat'),
      sortIndex: 0,
    ),
    teacher: 'Tanár',
    type: NameUidDesc(
      uid: 'h',
      name: 'hianyzas',
      description: 'Hiányzás',
    ),
    state: OmissionState.excused,
    proofType: NameUidDesc(
      uid: 'j',
      name: 'orvosi',
      description: 'Orvosi',
    ),
    mode: NameUidDesc(uid: 'm', name: 'orai', description: 'Órai'),
    lesson: OmittedLesson(
      start: date,
      end: date.add(const Duration(minutes: 45)),
      classNo: 1,
    ),
  );
}

Homework _makeHomework({
  required String uid,
  required String subjectName,
  required DateTime dueDate,
  String teacher = 'Dr. Nagy Péter',
}) {
  return Homework(
    uid: uid,
    subject: Subject(
      uid: 'subj-$subjectName',
      name: subjectName,
      category: NameUidDesc(uid: 'cat', name: 'cat', description: 'cat'),
      sortIndex: 0,
    ),
    subjectName: subjectName,
    teacherName: teacher,
    description: 'Oldd meg a 42. oldal feladatait.',
    startDate: dueDate.subtract(const Duration(days: 2)),
    dueDate: dueDate,
    creationDate: dueDate.subtract(const Duration(days: 2)),
    isCreatedByTeacher: true,
    isDone: false,
    canBeSubmitted: false,
    classGroup: UidObj(uid: 'cg-1'),
    canAttach: false,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    UserProfilePrefs.syncActiveGlobals(const UserProfilePrefs());
  });

  group('Item 12: Cumulative Running Average Grade Trend Chart', () {
    test('computeCumulativeWeightedAverages plots running weighted average chronologically', () {
      final equalWeightGrades = <Grade>[
        _makeGrade(uid: 'g1', value: 1, date: DateTime(2026, 9, 10), weight: 100),
        _makeGrade(uid: 'g2', value: 5, date: DateTime(2026, 9, 12), weight: 100),
        _makeGrade(uid: 'g3', value: 3, date: DateTime(2026, 9, 15), weight: 100),
      ];
      final equalRunning = computeCumulativeWeightedAverages(equalWeightGrades);
      expect(equalRunning.length, 3);
      expect(equalRunning[0], closeTo(1.00, 0.0001));
      expect(equalRunning[1], closeTo(3.00, 0.0001));
      expect(equalRunning[2], closeTo(3.00, 0.0001));

      final weightedGrades = <Grade>[
        _makeGrade(uid: 'w1', value: 1, date: DateTime(2026, 9, 10), weight: 100),
        _makeGrade(uid: 'w2', value: 5, date: DateTime(2026, 9, 12), weight: 200),
      ];
      final weightedRunning = computeCumulativeWeightedAverages(weightedGrades);
      expect(weightedRunning.length, 2);
      expect(weightedRunning[0], closeTo(1.00, 0.0001));
      expect(weightedRunning[1], closeTo((100 + 1000) / 300, 0.0001));
    });

    testWidgets('SubjectGradeTrendChart displays cumulative running average in tooltip on tap', (tester) async {
      final grades = <Grade>[
        _makeGrade(uid: 't1', value: 1, date: DateTime(2026, 9, 10), weight: 100),
        _makeGrade(uid: 't2', value: 5, date: DateTime(2026, 9, 12), weight: 100),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 340,
                child: SubjectGradeTrendChart(
                  grades: grades,
                  prefs: const UserProfilePrefs(),
                  average: 3.00,
                ),
              ),
            ),
          ),
        ),
      );

      final chart = find.byKey(const ValueKey<String>('subject-grade-trend-chart'));
      expect(chart, findsOneWidget);

      // Tap near right side to select the second grade (5 -> running average 3.00)
      final rect = tester.getRect(chart);
      await tester.tapAt(Offset(rect.right - 24, rect.top + 60));
      await tester.pump();

      expect(find.byKey(const ValueKey<String>('subject-chart-tooltip')), findsOneWidget);
      expect(find.textContaining('Átlag: 3.00'), findsOneWidget);
    });
  });

  group('Item 5: Absences Percentage Sorting & Clean Button Label', () {
    test('groupOmissionsBySubject sorts subjects descending by absence percentage', () {
      // Subject A: 3 missed out of 30 held = 10.0%
      // Subject B: 2 missed out of 10 held = 20.0% (fewer hours, HIGHER percentage!)
      // Subject C: 4 missed out of 16 held = 25.0%
      final omissions = <Omission>[
        for (int i = 0; i < 3; i++)
          _makeOmission(
            uid: 'a-$i',
            subjectUid: 'subj-a',
            subjectName: 'Matematika',
            date: DateTime(2026, 10, 1 + i),
          ),
        for (int i = 0; i < 2; i++)
          _makeOmission(
            uid: 'b-$i',
            subjectUid: 'subj-b',
            subjectName: 'Ének-zene',
            date: DateTime(2026, 10, 5 + i),
          ),
        for (int i = 0; i < 4; i++)
          _makeOmission(
            uid: 'c-$i',
            subjectUid: 'subj-c',
            subjectName: 'Fizika',
            date: DateTime(2026, 10, 10 + i),
          ),
      ];

      final groups = groupOmissionsBySubject(
        omissions,
        heldLessonsBySubject: const <String, int>{
          'matematika': 30,
          'ének-zene': 10,
          'fizika': 16,
        },
        referenceDate: DateTime(2026, 11, 1),
      );

      expect(groups.length, 3);
      expect(groups[0].subjectName, 'Fizika');
      expect(groups[0].absencePercentage, closeTo(25.0, 0.01));
      expect(groups[1].subjectName, 'Ének-zene');
      expect(groups[1].absencePercentage, closeTo(20.0, 0.01));
      expect(groups[2].subjectName, 'Matematika');
      expect(groups[2].absencePercentage, closeTo(10.0, 0.01));
    });

    test('more_screen uses clean "Összes hiányzás megtekintése" label without count suffix and vertical ShaderMask', () {
      final src = File('lib/screens/more_screen.dart').readAsStringSync();
      expect(src, contains("'Összes hiányzás megtekintése'"));
      expect(src, isNot(contains('Összes hiányzás megtekintése (\${summary.allOmissions.length} tétel)')));
      expect(src, contains("ValueKey<String>('attendance-list-fade-"));
    });
  });

  group('Item 6: Optional Homework Notifications ("Új házi")', () {
    test('newHomework defaults to disabled, supports custom templates, and fires on diff when enabled', () async {
      final service = KretaNotificationService();
      final defaultCfg = KretaNotificationConfig.defaults();
      expect(
        defaultCfg.forCategory(KretaNotificationCategory.newHomework).enabled,
        isFalse,
      );

      final session = StoredSession(
        accessToken: 'acc',
        refreshToken: 'ref',
        idToken: 'id',
        instituteCode: 'klik-test',
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
        userName: 'diak',
      );

      final initialHw = _makeHomework(
        uid: 'hw-1',
        subjectName: 'Történelem',
        dueDate: DateTime(2026, 12, 5),
      );
      final newHw = _makeHomework(
        uid: 'hw-2',
        subjectName: 'Fizika',
        dueDate: DateTime(2026, 12, 8),
        teacher: 'Kovács Béla',
      );

      DashboardData makeDash(List<Homework> hws) => DashboardData(
            student: null,
            activeSession: session,
            todaysLessons: const [],
            latestGrades: const [],
            allGrades: const [],
            homeworks: hws,
            tests: const [],
            omissions: const [],
            messages: const [],
          );

      // 1. Baseline sync does not emit notifications
      final baseTriggered = await service.processDashboardDiff(
        dashboard: makeDash([initialHw]),
        nowOverride: DateTime(2026, 12, 2, 10, 0),
      );
      expect(baseTriggered, isEmpty);

      // 2. Enable optional newHomework with custom template
      final enabledCfg = defaultCfg.withCategory(
        KretaNotificationCategory.newHomework,
        const NotificationCategoryConfig(
          enabled: true,
          titleTemplate: 'Házi ({subject})',
          bodyTemplate: 'Határidő: {due_date} • {teacher}',
        ),
      );
      await service.saveConfig(enabledCfg);

      // 3. Second sync with a new homework triggers the alert with subject + due date (no full body text)
      final triggered = await service.processDashboardDiff(
        dashboard: makeDash([initialHw, newHw]),
        nowOverride: DateTime(2026, 12, 2, 10, 30),
      );

      expect(triggered.length, 1);
      expect(triggered.first.category, KretaNotificationCategory.newHomework);
      expect(triggered.first.title, 'Házi (Fizika)');
      expect(triggered.first.body, 'Határidő: 12. 08. • Kovács Béla');
      expect(triggered.first.body, isNot(contains('42. oldal')));
      expect(triggered.first.payload?.type, 'homework');
      expect(triggered.first.payload?.id, 'hw-2');
    });
  });

  group('Item 8: Optional Stacked Home Tiles in Developer Options', () {
    test('UserProfilePrefs persists devStackedHomeTilesEnabled cleanly', () {
      const base = UserProfilePrefs();
      expect(base.devStackedHomeTilesEnabled, isFalse);

      final enabled = base.withDevStackedHomeTilesEnabled(true);
      expect(enabled.devStackedHomeTilesEnabled, isTrue);

      final restored = UserProfilePrefs.fromJson(enabled.toJson());
      expect(restored.devStackedHomeTilesEnabled, isTrue);
    });

    testWidgets('HomeSummaryCardStack shows scaled peek card, swipes cards, and opens all-cards sheet', (tester) async {
      final items = <HomeSummaryStackItem>[
        const HomeSummaryStackItem(
          id: 'lesson',
          label: 'Következő óra',
          icon: Icons.schedule_rounded,
          card: SizedBox(
            height: 96,
            child: Card(child: Center(child: Text('Matematika 4. óra'))),
          ),
        ),
        const HomeSummaryStackItem(
          id: 'transit',
          label: 'MenetrendGO',
          icon: Icons.directions_bus_rounded,
          card: SizedBox(
            height: 96,
            child: Card(child: Center(child: Text('7-es busz 5 perc múlva'))),
          ),
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: HomeSummaryCardStack(
              items: items,
              prefs: const UserProfilePrefs(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Matematika 4. óra'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('home-card-stack-peek-1')), findsOneWidget);
      expect(find.text('1/2 • Összes'), findsOneWidget);

      // Switch to second card via dot indicator
      await tester.tap(find.byKey(const ValueKey<String>('home-card-stack-dot-1')));
      await tester.pumpAndSettle();
      expect(find.text('7-es busz 5 perc múlva'), findsOneWidget);
      expect(find.text('2/2 • Összes'), findsOneWidget);

      // Open popup sheet displaying all summary cards at once
      await tester.tap(find.byKey(const ValueKey<String>('home-card-stack-expand-btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('home-card-stack-sheet')), findsOneWidget);
      expect(find.text('Matematika 4. óra'), findsOneWidget);
      expect(find.text('7-es busz 5 perc múlva'), findsWidgets);
    });
  });

  group('Item 9: Two-Tier Mommy Mode ("Alap" & "Explicit mommy" 18+)', () {
    test('Alap and Explicit tiers produce distinct personas with zero em/en-dashes', () {
      final basicGreeting = MommyHelper.greeting(
        'Bence',
        DateTime(2026, 12, 2, 10, 0),
        tierOverride: MommyModeTier.basic,
      );
      final explicitGreeting = MommyHelper.greeting(
        'Bence',
        DateTime(2026, 12, 2, 10, 0),
        tierOverride: MommyModeTier.explicit,
      );
      expect(basicGreeting, isNot(equals(explicitGreeting)));

      for (final tier in MommyModeTier.values) {
        final samples = <String>[
          MommyHelper.greeting('Bence', DateTime(2026, 12, 2, 6, 0), tierOverride: tier),
          MommyHelper.greeting('Bence', DateTime(2026, 12, 2, 12, 0), tierOverride: tier),
          MommyHelper.greeting('Bence', DateTime(2026, 12, 2, 20, 0), tierOverride: tier),
          MommyHelper.greeting('Bence', DateTime(2026, 12, 2, 23, 0), tierOverride: tier),
          MommyHelper.greetingSubtitle(
                rawSubtitle: 'Ma 2 számonkérésed lesz',
                noMoreLessonsToday: false,
                tierOverride: tier,
              ) ??
              '',
          for (int g = 1; g <= 5; g++) ...[
            MommyHelper.gradeReaction(g, tierOverride: tier),
            MommyHelper.shortGradeReaction(g, tierOverride: tier),
          ],
          MommyHelper.homeworkReaction(isCompleted: true, tierOverride: tier),
          MommyHelper.homeworkReaction(isCompleted: false, tierOverride: tier),
          MommyHelper.examReaction(tierOverride: tier),
          MommyHelper.absenceReaction(0, tierOverride: tier),
          MommyHelper.absenceReaction(3, tierOverride: tier),
          MommyHelper.scholarshipReaction(50000, average: 4.8, tierOverride: tier),
          MommyHelper.scholarshipReaction(0, average: 2.1, tierOverride: tier),
          MommyHelper.rewriteUiPhrase('Még nincsenek jegyeid', tierOverride: tier),
        ];

        for (final cat in [
          'newGrade',
          'newExam',
          'newHomework',
          'cancelledLesson',
          'substitution',
          'lateArrival',
          'absence',
          'newMessage',
        ]) {
          final n = MommyHelper.transformNotification(
            categoryId: cat,
            title: 'Cím',
            body: 'Tartalom',
            gradeValue: 1,
            subject: 'Matematika',
            tierOverride: tier,
          );
          samples.add(n.title);
          samples.add(n.body);
        }

        for (final s in samples) {
          expect(s.contains('\u2014'), isFalse, reason: 'Found em-dash in: $s');
          expect(s.contains('\u2013'), isFalse, reason: 'Found en-dash in: $s');
        }
      }
    });

    testWidgets('Selecting Explicit mommy triggers 18+ age confirmation gate before activation', (tester) async {
      final settings = SettingsProvider(
        initialPrefs: const UserProfilePrefs()
            .withMommyModeUnlocked(true)
            .withDevMommyModeEnabled(true),
      );
      final theme = ThemeProvider(settings);
      final commute = CommuteProvider(settings);
      addTearDown(() {
        commute.dispose();
        theme.dispose();
        settings.dispose();
      });

      await tester.pumpWidget(
        AppProvidersScope(
          settings: settings,
          theme: theme,
          commute: commute,
          child: MaterialApp(
            home: DeveloperAppearanceSubPage(
              initialPrefs: settings.prefs,
              onPrefsChanged: settings.updatePrefs,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final explicitBtn = find.byKey(const ValueKey<String>('dev-mommy-tier-explicit'));
      await tester.scrollUntilVisible(
        explicitBtn,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 180));
      await tester.pumpAndSettle();

      expect(settings.prefs.devMommyModeTier, MommyModeTier.basic);

      // 1. Tap Explicit -> 18+ confirmation dialog opens; cancelling keeps Alap
      await tester.tap(explicitBtn);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('mommy-explicit-age-dialog')), findsOneWidget);
      expect(find.textContaining('18'), findsWidgets);

      await tester.tap(find.byKey(const ValueKey<String>('mommy-explicit-age-cancel')));
      await tester.pumpAndSettle();
      expect(settings.prefs.devMommyModeTier, MommyModeTier.basic);

      // 2. Tap Explicit again -> confirming activates Explicit mommy (18+)
      await tester.tap(explicitBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('mommy-explicit-age-confirm')));
      await tester.pumpAndSettle();

      expect(settings.prefs.devMommyModeTier, MommyModeTier.explicit);
      expect(settings.prefs.devMommyExplicitAgeConfirmed, isTrue);
      expect(MommyHelper.activeTier, MommyModeTier.explicit);
    });
  });

  group('Item 1, 2, 3, 7, 10, 11: Native Assets, Zero Em/En-Dashes, Pill Widget & Active Lesson', () {
    test('zero em-dash or en-dash characters remain in user-facing UI/string files', () {
      const userFacingFiles = <String>[
        'lib/utils/mommy_helper.dart',
        'lib/screens/about_app_screen.dart',
        'lib/screens/grades_screen.dart',
        'lib/screens/notifications_settings_screen.dart',
        'lib/screens/school_year_schedule_screen.dart',
        'lib/services/ticket_service.dart',
        'lib/services/token_storage_service.dart',
        'lib/widgets/bug_report_sheet.dart',
        'lib/widgets/grade_charts.dart',
        'lib/widgets/privacy_legal_modal.dart',
        'lib/widgets/home_summary_card_stack.dart',
        'android/app/src/main/kotlin/hu/mlnlbrt/tintanaplo/KretaNotificationDispatcher.kt',
        'android/app/src/main/kotlin/hu/mlnlbrt/tintanaplo/TintaWidgetRenderer.kt',
        'android/app/src/main/res/layout/tinta_widget_2x2.xml',
      ];

      for (final path in userFacingFiles) {
        final content = File(path).readAsStringSync();
        expect(
          content.contains('\u2014'),
          isFalse,
          reason: '$path still contains an em-dash (U+2014)',
        );
        expect(
          content.contains('\u2013'),
          isFalse,
          reason: '$path still contains an en-dash (U+2013)',
        );
      }
    });

    test('Android pill widget has 999dp pill corners, clipToOutline, and equal 4-sided period badge padding', () {
      final pillBg = File('android/app/src/main/res/drawable/tinta_widget_pill_bg.xml')
          .readAsStringSync();
      expect(pillBg, contains('android:radius="999dp"'));

      final pillLayout = File('android/app/src/main/res/layout/tinta_widget_2x1_pill.xml')
          .readAsStringSync();
      expect(pillLayout, contains('android:clipToOutline="true"'));
      expect(pillLayout, contains('android:padding="8dp"'));

      final dispatcher = File(
        'android/app/src/main/kotlin/hu/mlnlbrt/tintanaplo/KretaNotificationDispatcher.kt',
      ).readAsStringSync();
      expect(dispatcher, contains('buildAdaptiveSquirclePath'));
      expect(dispatcher, contains('BitmapShader'));

      final homeScreen = File('lib/screens/home_screen.dart').readAsStringSync();
      expect(homeScreen, isNot(contains('home-ongoing-countdown-progress')));

      expect(
        AppIconPresetInfo.presets.any((p) => p.id == 'icon_christmas_lights'),
        isFalse,
      );
    });
  });
}
