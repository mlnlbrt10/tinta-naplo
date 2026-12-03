import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tinta_naplo/providers/app_providers.dart';
import 'package:tinta_naplo/screens/developer_options_screen.dart';
import 'package:tinta_naplo/screens/grades_screen.dart';
import 'package:tinta_naplo/services/kreta_client.dart';
import 'package:tinta_naplo/services/kreta_notification_service.dart';
import 'package:tinta_naplo/services/token_storage_service.dart';
import 'package:tinta_naplo/theme/oled_theme.dart';
import 'package:tinta_naplo/utils/greeting_utils.dart';
import 'package:tinta_naplo/utils/mommy_helper.dart';
import 'package:tinta_naplo/utils/uwu_helper.dart';
import 'package:tinta_naplo/widgets/grade_charts.dart';

Grade _sampleGrade({
  required String uid,
  required int value,
  required DateTime recordedAt,
  String subjectName = 'Matematika',
  int weight = 100,
}) {
  return Grade(
    uid: uid,
    recordDate: recordedAt,
    creationDate: recordedAt,
    subject: Subject(
      uid: 'subj-${subjectName.toLowerCase()}',
      name: subjectName,
      category: NameUidDesc(uid: 'c1', name: subjectName, description: subjectName),
      sortIndex: 1,
    ),
    classGroup: UidObj(uid: 'cg-1'),
    topic: 'Témazáró $uid',
    type: NameUidDesc(uid: 't1', name: 'evkozi_jegy_ertekeles', description: 'Évközi jegy'),
    mode: NameUidDesc(uid: 'm1', name: 'irasbeli', description: 'Írásbeli témazáró'),
    valueType: NameUidDesc(uid: 'v1', name: 'Osztalyzat', description: 'Osztályzat'),
    teacher: 'Dr. Nagy Péter',
    strValue: 'Jegy ($value)',
    shortStrValue: '$value',
    numericValue: value,
    weightPercentage: weight,
    sortIndex: 0,
  );
}

StoredSession _makeSession(String institute, String user) => StoredSession(
      accessToken: 'tok-$institute-$user',
      refreshToken: 'ref-$institute-$user',
      idToken: 'id-$institute-$user',
      instituteCode: institute,
      expiresAt: DateTime(2027, 6, 1),
      userName: user,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    UserProfilePrefs.syncActiveGlobals(const UserProfilePrefs());
  });

  group('Part 1: Obsolete Christmas icons completely removed', () {
    test('icon_christmas, icon_christmas_oled, and icon_christmas_lights assets & native aliases are deleted while 2 final variants exist', () {
      expect(File('assets/images/icon_christmas.png').existsSync(), isFalse);
      expect(File('assets/images/icon_christmas_oled.png').existsSync(), isFalse);
      expect(File('assets/icons/icon_christmas_lights.png').existsSync(), isFalse);
      expect(File('assets/icons/icon_christmas_cookies_oled.png').existsSync(), isTrue);
      expect(File('assets/icons/icon_christmas_cookies_red.png').existsSync(), isTrue);

      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, isNot(contains('MainActivityIconChristmas"')));
      expect(manifest, isNot(contains('MainActivityIconChristmasOled')));
      expect(manifest, isNot(contains('MainActivityIconChristmasLights')));
      expect(manifest, contains('MainActivityIconChristmasCookiesOled'));
      expect(manifest, contains('MainActivityIconChristmasCookiesRed'));

      final plist = File('ios/Runner/Info.plist').readAsStringSync();
      expect(plist, isNot(contains('<key>icon_christmas</key>')));
      expect(plist, isNot(contains('<key>icon_christmas_oled</key>')));
      expect(plist, isNot(contains('<key>icon_christmas_lights</key>')));
      expect(plist, contains('<key>icon_christmas_cookies_oled</key>'));
      expect(plist, contains('<key>icon_christmas_cookies_red</key>'));
    });
  });

  group('Part 2: Android Home Screen Widgets compliance (2x2 fix, 2x1 minimalist, 2x1 pill)', () {
    test('2x2 layout uses @RemoteView ImageView divider (zero raw <View>), 2x1 has progress bar, and Pill widget is registered', () {
      final layout2x2 = File('android/app/src/main/res/layout/tinta_widget_2x2.xml')
          .readAsStringSync();
      expect(layout2x2, isNot(contains('<View')));
      expect(layout2x2, contains('tinta_widget_divider'));

      final layout2x1 = File('android/app/src/main/res/layout/tinta_widget_2x1.xml')
          .readAsStringSync();
      expect(layout2x1, contains('widget_progress_bar'));

      expect(
        File('android/app/src/main/res/layout/tinta_widget_2x1_pill.xml').existsSync(),
        isTrue,
      );
      expect(
        File('android/app/src/main/res/drawable/tinta_widget_pill_bg.xml').existsSync(),
        isTrue,
      );
      expect(
        File('android/app/src/main/kotlin/hu/mlnlbrt/tintanaplo/TintaPillWidgetProvider.kt')
            .existsSync(),
        isTrue,
      );
      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('TintaPillWidgetProvider'));
      expect(manifest, contains('TintaExpandedWidgetProvider'));
      expect(manifest, contains('TintaCompactWidgetProvider'));
    });
  });

  group('Part 4: App-wide Mommy mód (mutually exclusive with UwU mód)', () {
    test('devMommyModeEnabled persists, toggles mutually exclusively with uwuModeEnabled, and transforms copy & notifications', () {
      const base = UserProfilePrefs();
      expect(base.devMommyModeEnabled, isFalse);
      expect(base.uwuModeEnabled, isFalse);

      final withUwu = base.copyWith(uwuModeEnabled: true);
      expect(withUwu.uwuModeEnabled, isTrue);
      expect(withUwu.devMommyModeEnabled, isFalse);

      final withMommy = withUwu
          .withMommyModeUnlocked(true)
          .withDevMommyModeEnabled(true);
      expect(withMommy.mommyModeUnlocked, isTrue);
      expect(withMommy.devMommyModeEnabled, isTrue);
      expect(withMommy.uwuModeEnabled, isFalse);

      final backToUwu = withMommy.copyWith(uwuModeEnabled: true);
      expect(backToUwu.uwuModeEnabled, isTrue);
      expect(backToUwu.devMommyModeEnabled, isFalse);

      final roundTripped = UserProfilePrefs.fromJson(withMommy.toJson());
      expect(roundTripped.mommyModeUnlocked, isTrue);
      expect(roundTripped.devMommyModeEnabled, isTrue);
      expect(roundTripped.uwuModeEnabled, isFalse);

      UserProfilePrefs.syncActiveGlobals(withMommy);
      expect(MommyHelper.isEnabled, isTrue);
      expect(UwuHelper.isEnabled, isFalse);

      // Grade 1..5 reactions
      for (int g = 1; g <= 5; g++) {
        expect(MommyHelper.gradeReaction(g), isNotEmpty);
        expect(MommyHelper.shortGradeReaction(g), isNotEmpty);
      }
      expect(MommyHelper.gradeReaction(5).toLowerCase(), contains('good boy'));
      expect(MommyHelper.gradeReaction(1).toLowerCase(), contains('bad boy'));

      // Greetings & notifications
      final greet = GreetingUtils.buildGreeting(
        now: DateTime(2026, 12, 1, 8, 30),
        name: 'Bence',
      );
      expect(greet, contains('Mommy'));

      final notif = MommyHelper.transformNotification(
        categoryId: 'newGrade',
        title: 'Új jegy: 5',
        body: 'Matematika',
        gradeValue: 5,
      );
      expect(notif.title, contains('Mommy'));
    });

    testWidgets('Developer Options displays Mommy mód switch next to UwU mód when unlocked', (tester) async {
      UserProfilePrefs current =
          const UserProfilePrefs().withMommyModeUnlocked(true);
      await tester.pumpWidget(
        MaterialApp(
          theme: OledTheme.buildTheme(prefs: current),
          home: StatefulBuilder(
            builder: (ctx, setState) => DeveloperAppearanceSubPage(
              initialPrefs: current,
              onPrefsChanged: (next) => setState(() => current = next),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final uwuTitle = find.text('UwU mód');
      await tester.scrollUntilVisible(
        uwuTitle,
        140,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(uwuTitle, findsOneWidget);
      final mommySwitch = find.byKey(const ValueKey<String>('dev-mommy-mode-switch'));
      await tester.scrollUntilVisible(
        mommySwitch,
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(
        tester.element(mommySwitch),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      expect(find.text('Mommy mód'), findsOneWidget);
      await tester.tap(mommySwitch);
      await tester.pumpAndSettle();
      expect(current.devMommyModeEnabled, isTrue);
      expect(current.uwuModeEnabled, isFalse);
    });
  });

  group('Part 5.2: Multi-Account storage & per-account isolation', () {
    test('SettingsProvider isolates completed homework IDs per activeAccountKey', () async {
      final settings = SettingsProvider();
      addTearDown(settings.dispose);

      await settings.setActiveAccountKey('schoolA|student1');
      await settings.setHomeworkKeyCompleted('hw-1', true);
      expect(settings.isHomeworkKeyCompleted('hw-1'), isTrue);

      await settings.setActiveAccountKey('schoolB|student2');
      expect(settings.isHomeworkKeyCompleted('hw-1'), isFalse);
      await settings.setHomeworkKeyCompleted('hw-2', true);

      await settings.setActiveAccountKey('schoolA|student1');
      expect(settings.isHomeworkKeyCompleted('hw-1'), isTrue);
      expect(settings.isHomeworkKeyCompleted('hw-2'), isFalse);
    });

    test('SavedKretaAccount JSON round-trip preserves metadata & keys cleanly', () {
      final s1 = _makeSession('klik-01', 'kovacs.anna');
      final acc = SavedKretaAccount(
        accountKey: TokenStorageService.accountKeyForSession(s1),
        session: s1,
        studentName: 'Kovács Anna',
        instituteName: 'Arany János Gimnázium',
      );
      final decoded = SavedKretaAccount.fromJson(acc.toJson());
      expect(decoded, isNotNull);
      expect(decoded!.accountKey, acc.accountKey);
      expect(decoded.studentName, 'Kovács Anna');
      expect(decoded.instituteName, 'Arany János Gimnázium');
      expect(decoded.session.instituteCode, 'klik-01');
    });
  });

  group('Part 5.3 & 5.4: Pure white grade badges, distinct yellow grade 3 & interactive charts', () {
    test('Grade 3 defaults to warm yellow 0xFFEAB308 and migrates legacy 0xFFF9A825 / 0xFFD97706', () {
      expect(OledTheme.gradeColor(3).toARGB32(), 0xFFEAB308);
      expect(UserProfilePrefs.defaultGradeColors[3], 0xFFEAB308);
      expect(
        OledTheme.gradeColor(3).toARGB32(),
        isNot(equals(OledTheme.gradeColor(2).toARGB32())),
      );
      final migrated = UserProfilePrefs.fromJson(<String, dynamic>{
        'customGradeColors': <String, dynamic>{'3': 0xFFF9A825},
      });
      expect(migrated.colorForGrade(3).toARGB32(), 0xFFEAB308);
      final migratedAmber = UserProfilePrefs.fromJson(<String, dynamic>{
        'customGradeColors': <String, dynamic>{'3': 0xFFD97706},
      });
      expect(migratedAmber.colorForGrade(3).toARGB32(), 0xFFEAB308);
    });

    testWidgets('TranslucentGradeBadge uses pure white (#FFFFFF) text for all grades 1..5', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                for (int g = 1; g <= 5; g++)
                  TranslucentGradeBadge(
                    key: ValueKey<String>('grade-badge-$g'),
                    text: '$g',
                    color: OledTheme.gradeColor(g),
                  ),
              ],
            ),
          ),
        ),
      );

      for (int g = 1; g <= 5; g++) {
        final txt = tester.widget<Text>(
          find.descendant(
            of: find.byKey(ValueKey<String>('grade-badge-$g')),
            matching: find.byType(Text),
          ),
        );
        expect(txt.style?.color, Colors.white);
      }
    });

    testWidgets('GradeDistributionChart and SubjectGradeTrendChart render & respond to tap interaction', (tester) async {
      final grades = [
        _sampleGrade(uid: 'g1', value: 5, recordedAt: DateTime(2026, 9, 10)),
        _sampleGrade(uid: 'g2', value: 4, recordedAt: DateTime(2026, 9, 25)),
        _sampleGrade(uid: 'g3', value: 3, recordedAt: DateTime(2026, 10, 10)),
        _sampleGrade(uid: 'g4', value: 5, recordedAt: DateTime(2026, 10, 20)),
      ];
      await tester.pumpWidget(
        MaterialApp(
          theme: OledTheme.buildTheme(prefs: const UserProfilePrefs()),
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  const GradeDistributionChart(
                    counts: <int, int>{5: 2, 4: 1, 3: 1, 2: 0, 1: 0},
                    totalGrades: 4,
                    weightedAverage: 4.25,
                    arithmeticAverage: 4.25,
                    prefs: UserProfilePrefs(),
                  ),
                  const SizedBox(height: 12),
                  SubjectGradeTrendChart(
                    grades: grades,
                    prefs: const UserProfilePrefs(),
                    average: 4.25,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('grade-distribution-chart')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('subject-grade-trend-chart')), findsOneWidget);

      // Tap grade 5 column in distribution chart -> shows detailed percentage readout
      await tester.tap(find.text('50%'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('grade-dist-selection-5')), findsOneWidget);
      expect(find.textContaining('Jeles'), findsOneWidget);
    });
  });

  group('Part 5.8, 5.9, 5.10: Notification deep-links, dynamic icons & shared deduplication', () {
    test('NotificationDeepLinkPayload serializes and parses cleanly', () {
      const payload = NotificationDeepLinkPayload(
        type: 'grade',
        id: 'grade-uid-42',
        date: '2026-12-01',
      );
      final parsed = NotificationDeepLinkPayload.tryParse(payload.toJsonString());
      expect(parsed, isNotNull);
      expect(parsed!.type, 'grade');
      expect(parsed.id, 'grade-uid-42');
      expect(parsed.date, '2026-12-01');
    });

    test('Shared dedup key prevents duplicate notification when background worker already marked item notified', () async {
      final session = _makeSession('klik-dedup', 'bence');
      final acctKey = TokenStorageService.accountKeyForSession(session);
      final sp = await SharedPreferences.getInstance();

      // Establish baseline first
      final service = KretaNotificationService();
      final g1 = _sampleGrade(uid: 'g-old', value: 4, recordedAt: DateTime(2026, 11, 1));
      final g2 = _sampleGrade(uid: 'g-new', value: 5, recordedAt: DateTime(2026, 12, 1));

      await service.processDashboardDiff(
        dashboard: DashboardData(
          activeSession: session,
          student: null,
          todaysLessons: const [],
          latestGrades: [g1],
          allGrades: [g1],
          homeworks: const [],
          tests: const [],
        ),
      );

      // Simulate Kotlin KretaSyncWorker marking g-new as already notified!
      await KretaNotificationService.markNotified(sp, acctKey, 'grade', 'g-new');

      final triggered = await service.processDashboardDiff(
        dashboard: DashboardData(
          activeSession: session,
          student: null,
          todaysLessons: const [],
          latestGrades: [g2, g1],
          allGrades: [g1, g2],
          homeworks: const [],
          tests: const [],
        ),
      );
      expect(triggered, isEmpty);
    });

    test('Dynamic notification icons (normal & Christmas monochrome vectors) exist and KEEP policy is configured', () {
      expect(
        File('android/app/src/main/res/drawable/ic_notification.xml').existsSync(),
        isTrue,
      );
      expect(
        File('android/app/src/main/res/drawable/ic_notification_christmas.xml')
            .existsSync(),
        isTrue,
      );
      final dispatcher = File(
        'android/app/src/main/kotlin/hu/mlnlbrt/tintanaplo/KretaNotificationDispatcher.kt',
      ).readAsStringSync();
      expect(dispatcher, contains('ExistingPeriodicWorkPolicy.KEEP'));
      expect(dispatcher, contains('ic_notification_christmas'));
      expect(dispatcher, contains('ic_notification'));
    });
  });
}
