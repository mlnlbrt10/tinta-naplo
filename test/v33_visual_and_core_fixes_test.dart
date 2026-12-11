import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:tinta_naplo/screens/grades_screen.dart';
import 'package:tinta_naplo/screens/home_screen.dart';
import 'package:tinta_naplo/screens/more_screen.dart';
import 'package:tinta_naplo/services/bug_report_service.dart';
import 'package:tinta_naplo/services/github_updater_service.dart';
import 'package:tinta_naplo/services/held_lessons_service.dart';
import 'package:tinta_naplo/services/kreta_client.dart';
import 'package:tinta_naplo/services/kreta_notification_service.dart';
import 'package:tinta_naplo/services/school_year_schedule_service.dart';
import 'package:tinta_naplo/services/token_storage_service.dart';
import 'package:tinta_naplo/theme/oled_theme.dart';
import 'package:tinta_naplo/widgets/bug_report_sheet.dart';
import 'package:tinta_naplo/widgets/frosted_inspection_modal.dart';
import 'package:tinta_naplo/widgets/glass_card.dart';
import 'package:tinta_naplo/widgets/grade_charts.dart';
import 'package:tinta_naplo/widgets/simple_markdown_body.dart';

StoredSession _testSession() => StoredSession(
      accessToken: 'acc',
      refreshToken: 'ref',
      idToken: 'id',
      instituteCode: 'klik-v33',
      userName: 'tesztuser',
      expiresAt: DateTime.now().add(const Duration(hours: 2)),
    );

Grade _makeGrade({
  required String uid,
  required String subjectName,
  required int value,
  int weight = 100,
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
    'Tema': 'Témazáró',
    'Tipus': {'Uid': 'ev', 'Nev': 'Evkozi', 'Leiras': 'Évközi'},
    'Mod': {'Uid': 'm', 'Nev': 'Irasbeli', 'Leiras': 'Írásbeli'},
    'ErtekFajta': {'Uid': 'j', 'Nev': 'Jegy', 'Leiras': 'Jegy'},
    'ErtekeloTanarNeve': 'Dr. Nagy Béla',
    'SzamErtek': value,
    'SzovegesErtek': '$value',
    'SzovegesErtekelesRovidNev': '$value',
    'SulySzazalekErteke': weight,
    'SortIndex': 1,
  });
}

Lesson _makeLesson({
  required String uid,
  required DateTime start,
  required String subjectName,
  String? subjectUid,
  int lessonNumber = 1,
  bool cancelled = false,
  String? substituteTeacher,
  String? homeworkUid,
}) {
  final end = start.add(const Duration(minutes: 45));
  final dayIso = '${start.toIso8601String().split('T').first}T00:00:00Z';
  return Lesson(
    uid: uid,
    date: dayIso,
    start: start,
    end: end,
    name: subjectName,
    subject: Subject(
      uid: subjectUid ?? 'sub_$subjectName',
      name: subjectName,
      category: NameUidDesc(uid: 'c', name: subjectName, description: ''),
      sortIndex: lessonNumber,
    ),
    lessonNumber: lessonNumber,
    lessonSeqNumber: lessonNumber,
    teacher: 'Eredeti Tanár',
    substituteTeacher: substituteTeacher,
    roomName: '204',
    type: NameUidDesc(uid: 't', name: 'Tanora', description: 'Tanóra'),
    state: cancelled
        ? NameUidDesc(uid: 'e', name: 'Elmaradt', description: 'Elmaradt')
        : NameUidDesc(uid: 'm', name: 'Megtartott', description: 'Megtartott'),
    homeworkUid: homeworkUid,
    canStudentEditHomework: false,
    isHomeworkComplete: false,
    attachments: const [],
    isDigitalLesson: false,
    digitalSupportDeviceTypeList: const [],
    createdAt: start,
    lastModifiedAt: start,
  );
}

Homework _makeHomework({
  required String uid,
  required DateTime dueDate,
  required String subjectName,
  required String description,
}) {
  return Homework(
    uid: uid,
    subject: Subject(
      uid: 'sub_$subjectName',
      name: subjectName,
      category: NameUidDesc(uid: 'cat', name: subjectName, description: ''),
      sortIndex: 0,
    ),
    subjectName: subjectName,
    teacherName: 'Teszt Tanár',
    description: description,
    startDate: dueDate.subtract(const Duration(days: 1)),
    dueDate: dueDate,
    creationDate: dueDate.subtract(const Duration(days: 1)),
    isCreatedByTeacher: true,
    isDone: false,
    canBeSubmitted: false,
    classGroup: UidObj(uid: 'grp-1'),
    canAttach: false,
  );
}

Test _makeTest({
  required String uid,
  required DateTime date,
  required String subjectName,
  String? theme,
  int lessonNumber = 2,
}) {
  return Test(
    uid: uid,
    date: date,
    reportDate: date.subtract(const Duration(days: 3)),
    teacherName: 'Kiss Anna',
    lessonNumber: lessonNumber,
    subject: Subject(
      uid: 'sub_$subjectName',
      name: subjectName,
      category: NameUidDesc(uid: 'cat', name: subjectName, description: ''),
      sortIndex: 0,
    ),
    subjectName: subjectName,
    theme: theme,
    method: NameUidDesc(
      uid: 'm_$uid',
      name: 'Dolgozat',
      description: 'Dolgozat',
    ),
    classGroup: UidObj(uid: 'grp-1'),
  );
}

Omission _makeOmission({
  required String uid,
  required String subjectUid,
  required String subjectName,
  required DateTime date,
  OmissionState state = OmissionState.excused,
}) {
  final start = DateTime(date.year, date.month, date.day, 8, 0);
  final end = start.add(const Duration(minutes: 45));
  return Omission.fromJson({
    'Uid': uid,
    'Tantargy': {
      'Uid': subjectUid,
      'Nev': subjectName,
      'Kategoria': {'Uid': 'cat', 'Nev': subjectName, 'Leiras': subjectName},
      'SortIndex': 1,
    },
    'Ora': {
      'KezdoDatum': start.toUtc().toIso8601String(),
      'VegDatum': end.toUtc().toIso8601String(),
      'Oraszam': 1,
    },
    'Datum': date.toUtc().toIso8601String(),
    'RogzitoTanarNeve': 'Teszt Tanár',
    'Tipus': {
      'Uid': 'hiany',
      'Nev': 'OrarolValoHianyzas',
      'Leiras': 'Óráról való hiányzás',
    },
    'KesesPercben': null,
    'KeszitesDatuma': start.toUtc().toIso8601String(),
    'IgazolasAllapota': state.key,
  });
}

class _StaticDashboardKretaClient extends KretaClient {
  final DashboardData data;
  _StaticDashboardKretaClient(this.data)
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

  @override
  Future<List<Lesson>> fetchTimetableForRange(
    StoredSession session, {
    required DateTime from,
    required DateTime to,
  }) async =>
      data.todaysLessons;
}

void main() {
  group('PART A: Calm OLED Dark Cards & Clean Visual Hierarchy', () {
    testWidgets(
      'SoftGlassCard uses calm #111413 OLED surface with subtle 1px #1E2321 hairline border (Liquid Glass OFF)',
      (tester) async {
        const oledFlatPrefs = UserProfilePrefs(
          themeStyle: AppThemeStyle.oledPureBlack,
          liquidGlassEnabled: false,
        );
        final theme = OledTheme.buildTheme(prefs: oledFlatPrefs);
        expect(theme.scaffoldBackgroundColor, Colors.black);
        expect(theme.colorScheme.surfaceContainer, const Color(0xFF111413));

        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: const Scaffold(
              body: SoftGlassCard(
                prefs: oledFlatPrefs,
                child: Text('OLED Card'),
              ),
            ),
          ),
        );
        await tester.pump();

        final container = tester.widget<Container>(
          find.descendant(
            of: find.byType(SoftGlassCard),
            matching: find.byType(Container),
          ),
        );
        final deco = container.decoration! as BoxDecoration;
        expect(deco.color, const Color(0xFF111413));
        expect(deco.border, isNotNull);
        expect((deco.border! as Border).top.color, const Color(0xFF1E2321));
        expect((deco.border! as Border).top.width, closeTo(1.0, 0.01));
      },
    );
  });

  group('PART B.2: Multi-Attachment Bug Reports & 20 MB Video / 25 MB Total Limit', () {
    test('Rejects videos > 20 MB and combined attachment payloads > 25 MB', () {
      final overVideo = BugReportService.validateAttachment(
        path: '/tmp/v.mp4',
        name: 'v.mp4',
        sizeBytes: 21 * 1024 * 1024,
        isVideo: true,
      );
      expect(overVideo.isValid, isFalse);
      expect(overVideo.errorMessage, contains('20 MB'));

      final okVideo = BugReportService.validateAttachment(
        path: '/tmp/v_ok.mp4',
        name: 'v_ok.mp4',
        sizeBytes: 18 * 1024 * 1024,
        isVideo: true,
      );
      expect(okVideo.isValid, isTrue);

      final overTotal = BugReportService.validateAttachment(
        path: '/tmp/img.png',
        name: 'img.png',
        sizeBytes: 8 * 1024 * 1024,
        isVideo: false,
        currentTotalBytes: 18 * 1024 * 1024,
      );
      expect(overTotal.isValid, isFalse);
      expect(overTotal.errorMessage, contains('25 MB'));
    });

    testWidgets(
      'BugReportSheet supports attaching multiple images/videos, removing individually, and shows error above 20 MB video cap',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final tempDir = Directory.systemTemp.createTempSync('tinta_multi_');
        final img1 = File('${tempDir.path}/first.png')
          ..writeAsBytesSync(const [137, 80, 78, 71]);
        final img2 = File('${tempDir.path}/second.png')
          ..writeAsBytesSync(const [137, 80, 78, 71]);
        addTearDown(() {
          PaintingBinding.instance.imageCache.clear();
          if (tempDir.existsSync()) {
            try {
              tempDir.deleteSync(recursive: true);
            } on FileSystemException {
              // Windows may hold a brief handle on decoded temp images during teardown.
            }
          }
        });

        String capturedBody = '';
        final mockClient = MockClient.streaming((req, stream) async {
          final bytes = await stream.toBytes();
          capturedBody = utf8.decode(bytes, allowMalformed: true);
          return http.StreamedResponse(
            Stream.value(utf8.encode('{"ok":true}')),
            201,
          );
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: OledTheme.buildTheme(prefs: const UserProfilePrefs()),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => showBugReportSheet(
                      context,
                      prefs: const UserProfilePrefs(),
                      httpClient: mockClient,
                      pickMultiImageOverride: () async => [
                        XFile(img1.path, name: 'first.png'),
                        XFile(img2.path, name: 'second.png'),
                      ],
                    ),
                    child: const Text('Open Bug Sheet'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Bug Sheet'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Képernyőkép csatolása'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Képernyőkép csatolása'));
        await tester.pumpAndSettle();

        expect(find.text('first.png'), findsOneWidget);
        expect(find.text('second.png'), findsOneWidget);

        // Remove first attachment via its × button
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('bug-attachment-remove-0')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('bug-attachment-remove-0')),
        );
        await tester.pumpAndSettle();
        expect(find.text('first.png'), findsNothing);
        expect(find.text('second.png'), findsOneWidget);

        // Re-add first image and submit both
        await tester.ensureVisible(find.text('Képernyőkép csatolása'));
        await tester.tap(find.text('Képernyőkép csatolása'));
        await tester.pumpAndSettle();
        expect(find.text('first.png'), findsOneWidget);
        expect(find.text('second.png'), findsOneWidget);

        await tester.enterText(
          find.byType(TextField),
          'Több csatolmányos teszt hiba',
        );
        await tester.pumpAndSettle();
        final sheetScroll = find.byType(SingleChildScrollView).last;
        await tester.drag(sheetScroll, const Offset(0, -500));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Küldés'));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pumpAndSettle();

        expect(capturedBody, contains('filename="second.png"'));
        expect(capturedBody, contains('filename="first.png"'));
      },
    );
  });

  group('PART B.3: Proactive Upcoming Substitutions & Zero Post-Lesson Alerts', () {
    test(
      'Fires alert for upcoming substitution BEFORE lesson starts and strictly suppresses substitutions for already ended lessons',
      () async {
        SharedPreferences.setMockInitialValues({});
        const channel = MethodChannel('test_v33_sub_timing');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async => true);
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });

        final service = KretaNotificationService(channel: channel);
        final session = _testSession();
        final now = DateTime(2026, 11, 23, 10, 0);

        // Baseline sync
        final baselineDash = DashboardData(
          student: null,
          todaysLessons: [
            _makeLesson(
              uid: 'past-1',
              start: DateTime(2026, 11, 23, 8, 0), // ended 08:45 (< 10:00)
              subjectName: 'Matematika',
              lessonNumber: 1,
            ),
            _makeLesson(
              uid: 'future-today',
              start: DateTime(2026, 11, 23, 11, 0), // starts 11:00 (> 10:00)
              subjectName: 'Fizika',
              lessonNumber: 4,
            ),
          ],
          allGrades: const [],
          latestGrades: const [],
          homeworks: const [],
          tests: const [],
          activeSession: session,
        );
        final futureTomorrow = _makeLesson(
          uid: 'future-tomorrow',
          start: DateTime(2026, 11, 24, 9, 0),
          subjectName: 'Kémia',
          lessonNumber: 2,
        );
        expect(
          await service.processDashboardDiff(
            dashboard: baselineDash,
            extraLessons: [futureTomorrow],
            nowOverride: now,
          ),
          isEmpty,
        );

        // Next sync: past lesson retroactively marked substituted + upcoming tomorrow lesson substituted
        final updatedDash = DashboardData(
          student: null,
          todaysLessons: [
            _makeLesson(
              uid: 'past-1',
              start: DateTime(2026, 11, 23, 8, 0),
              subjectName: 'Matematika',
              lessonNumber: 1,
              substituteTeacher: 'Későn Rögzített Tanár',
            ),
            _makeLesson(
              uid: 'future-today',
              start: DateTime(2026, 11, 23, 11, 0),
              subjectName: 'Fizika',
              lessonNumber: 4,
            ),
          ],
          allGrades: const [],
          latestGrades: const [],
          homeworks: const [],
          tests: const [],
          activeSession: session,
        );
        final futureTomorrowSub = _makeLesson(
          uid: 'future-tomorrow',
          start: DateTime(2026, 11, 24, 9, 0),
          subjectName: 'Kémia',
          lessonNumber: 2,
          substituteTeacher: 'Helyettesítő Tamás',
        );

        final alerts = await service.processDashboardDiff(
          dashboard: updatedDash,
          extraLessons: [futureTomorrowSub],
          nowOverride: now,
        );
        expect(alerts, hasLength(1));
        expect(alerts.first.category, KretaNotificationCategory.substitution);
        expect(alerts.first.title, contains('Kémia'));
        expect(alerts.first.body, contains('Helyettesítő Tamás'));
      },
    );
  });

  group('PART B.4: Timetable Lesson Popup Corner Homework & Exam Bubbles', () {
    testWidgets(
      'Displays interactive top-right Házi and Számonkérés corner bubbles and opens their detail sheets on tap',
      (tester) async {
        final lessonStart = DateTime(2026, 11, 24, 9, 0);
        final lesson = _makeLesson(
          uid: 'l-corner-1',
          start: lessonStart,
          subjectName: 'Történelem',
          lessonNumber: 2,
          homeworkUid: 'hw-corner-1',
        );
        final hw = _makeHomework(
          uid: 'hw-corner-1',
          dueDate: lessonStart,
          subjectName: 'Történelem',
          description: 'Tankönyv 42. oldal 3. feladat megoldása',
        );
        final exam = _makeTest(
          uid: 't-corner-1',
          date: lessonStart,
          subjectName: 'Történelem',
          theme: 'Reformkor témazáró',
          lessonNumber: 2,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: OledTheme.buildTheme(prefs: const UserProfilePrefs()),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => showLessonInspectionModal(
                      context,
                      lesson,
                      prefs: const UserProfilePrefs(),
                      homework: hw,
                      tests: [exam],
                    ),
                    child: const Text('Open Lesson'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Lesson'));
        await tester.pumpAndSettle();

        final hwBubble = find.byKey(
          const ValueKey<String>('lesson-modal-homework-bubble'),
        );
        final examBubble = find.byKey(
          const ValueKey<String>('lesson-modal-exam-bubble'),
        );
        expect(hwBubble, findsOneWidget);
        expect(examBubble, findsOneWidget);

        // Tap Exam corner bubble -> opens exam details sheet
        await tester.tap(examBubble);
        await tester.pumpAndSettle();
        expect(find.text('Reformkor témazáró'), findsOneWidget);

        // Dismiss exam modal and tap Homework corner bubble -> opens homework details
        await tester.tapAt(const Offset(20, 40));
        await tester.pumpAndSettle();
        await tester.tap(hwBubble);
        await tester.pumpAndSettle();
        expect(find.text('Határidő'), findsOneWidget);
        expect(
          find.textContaining('Tankönyv 42. oldal 3. feladat'),
          findsWidgets,
        );
      },
    );
  });

  group('PART B.6: Redesigned OTA Bottom Sheet with Markdown Changelog', () {
    testWidgets(
      'Renders Markdown headings, bold, italic, bullet list, and inline code inside bottom sheet on Android',
      (tester) async {
        const notes = '''
# Tinta Napló v3.3
## Újdonságok
- **Átlagszámoló** új névvel és *letisztult* felülettel
- Javítva a `KretaSyncWorker` értesítési időzítése
''';

        await tester.pumpWidget(
          MaterialApp(
            theme: OledTheme.buildTheme(prefs: const UserProfilePrefs()),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => GitHubUpdaterService.showFrostedUpdateDialog(
                      context,
                      currentVersion: '3.2.0',
                      release: const GitHubReleaseInfo(
                        tagName: 'v3.3.0',
                        title: 'Tinta Napló v3.3.0',
                        releaseNotes: notes,
                        htmlUrl: 'https://github.com/mlnlbrt10/tinta-naplo/releases',
                        apkDownloadUrl: 'https://example.com/tinta.apk',
                      ),
                    ),
                    child: const Text('Show OTA'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Show OTA'));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('ota-update-bottom-sheet')),
          findsOneWidget,
        );
        expect(find.byType(SimpleMarkdownBody), findsOneWidget);
        expect(find.text('Új verzió érhető el!'), findsOneWidget);
        expect(find.text('Tinta Napló v3.3'), findsOneWidget);
        expect(find.text('Újdonságok'), findsOneWidget);
        expect(find.text('KretaSyncWorker'), findsOneWidget);
        expect(find.text('Frissítés most'), findsOneWidget);
      },
    );
  });

  group('PART B.7 & B.8: Swipe Gesture Target & Bouncy Edge Overscroll', () {
    testWidgets(
      'Main tabs PageView enforces NeverScrollableScrollPhysics so horizontal gestures never desync or fight inner sub-tab/day swipes',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        FlutterSecureStorage.setMockInitialValues({});
        tester.view.physicalSize = const Size(420, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final now = DateTime(2026, 11, 23, 10, 0);
        final session = _testSession();
        final data = DashboardData(
          student: null,
          todaysLessons: [
            _makeLesson(
              uid: 'l-sw-1',
              start: DateTime(2026, 11, 23, 11, 0),
              subjectName: 'Fizika',
            ),
          ],
          allGrades: [
            _makeGrade(uid: 'g-sw-1', subjectName: 'Matematika', value: 5),
          ],
          latestGrades: [
            _makeGrade(uid: 'g-sw-1', subjectName: 'Matematika', value: 5),
          ],
          homeworks: const [],
          tests: const [],
          activeSession: session,
        );
        final prefs = const UserProfilePrefs()
            .withHorizontalSwipeTarget(HorizontalSwipeTarget.mainTabs);

        await tester.pumpWidget(
          MaterialApp(
            theme: OledTheme.buildTheme(prefs: prefs),
            home: HomeScreen(
              initialSession: session,
              initialCachedData: data,
              kretaClient: _StaticDashboardKretaClient(data),
              prefs: prefs,
              onPrefsChanged: (_) {},
              onLogout: () {},
              clock: () => now,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final mainPagerFinder = find.byKey(
          const ValueKey<String>('main-tabs-pageview'),
        );
        expect(mainPagerFinder, findsOneWidget);
        final pager = tester.widget<PageView>(mainPagerFinder);
        expect(pager.physics, isA<NeverScrollableScrollPhysics>());

        // Dragging left on root PageView must NOT switch tabs (bottom nav owns tab switches)
        await tester.drag(mainPagerFinder, const Offset(-320, 0));
        await tester.pumpAndSettle();
        expect(find.text('Összesített súlyozott átlag'), findsNothing);
      },
    );
  });

  group('PART B.9: Optional Ösztöndíj kalkulátor Toggle & Grade-Summary Fallback', () {
    testWidgets(
      'Disabling scholarshipCalculatorEnabled hides HUF scholarship UI and renders compact average + grade count breakdown',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final disabledPrefs = const UserProfilePrefs()
            .withScholarshipCalculatorEnabled(false);
        final grades = [
          _makeGrade(uid: 'g1', subjectName: 'Matematika', value: 5),
          _makeGrade(uid: 'g2', subjectName: 'Matematika', value: 5),
          _makeGrade(uid: 'g3', subjectName: 'Fizika', value: 4),
          _makeGrade(uid: 'g4', subjectName: 'Kémia', value: 3),
        ];

        await tester.pumpWidget(
          MaterialApp(
            theme: OledTheme.buildTheme(prefs: disabledPrefs),
            home: Scaffold(
              body: GradesScreen(
                allGrades: grades,
                prefs: disabledPrefs,
                onPrefsChanged: (_) {},
                onRefresh: () async {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Összesített súlyozott átlag'));
        await tester.pumpAndSettle();

        expect(find.text('Átlag és jegyösszesítő'), findsOneWidget);
        expect(find.text('Ösztöndíj kalkulátor'), findsNothing);
        expect(find.text('Szakirányú'), findsNothing);
        expect(find.text('Ágazati (9-10.)'), findsNothing);
        expect(find.textContaining('Ft/hó'), findsNothing);
        expect(find.text('Súlyozott átlag'), findsOneWidget);
        expect(find.text('Számtani átlag'), findsOneWidget);
        expect(find.byType(SubjectGradeBreakdownStrip), findsOneWidget);
        expect(find.text('2x'), findsOneWidget);
        expect(find.text('1x'), findsNWidgets(2));
        expect(find.text('0x'), findsNWidgets(2));
      },
    );
  });

  group('PART B.10: Cached Historical Held Lessons Counter for Hiányzások', () {
    test(
      'Counts actual non-cancelled lessons <= now by Tantargy.Uid, persists past completed weeks, never subtracts absences, and guarantees total >= missed',
      () async {
        SharedPreferences.setMockInitialValues({});
        final session = _testSession();
        final now = DateTime(2026, 9, 16, 12, 0); // Wednesday of week 3
        final schedule = SchoolYearSchedule(
          schoolYearLabel: '2026/2027',
          sourceLabel: 'Test',
          fetchedAt: now,
          events: [
            SchoolYearEvent(
              id: 'first-day',
              title: 'Első tanítási nap',
              startDate: DateTime(2026, 9, 1),
              endDate: DateTime(2026, 9, 1),
              type: SchoolYearEventType.specialDay,
            ),
          ],
        );

        final fetchedRanges = <String>[];
        Future<List<Lesson>> fetchWeek(DateTime from, DateTime to) async {
          final key = '${from.year}-${from.month.toString().padLeft(2, '0')}-${from.day.toString().padLeft(2, '0')}';
          fetchedRanges.add(key);
          if (key == '2026-08-31') {
            return [
              // Aug 31 is before Sept 1 -> must NOT be counted
              _makeLesson(
                uid: 'w1-pre',
                start: DateTime(2026, 8, 31, 8, 0),
                subjectUid: 'uid-math',
                subjectName: 'Matematika',
              ),
              _makeLesson(
                uid: 'w1-1',
                start: DateTime(2026, 9, 1, 8, 0),
                subjectUid: 'uid-math',
                subjectName: 'Matematika',
              ),
              _makeLesson(
                uid: 'w1-2',
                start: DateTime(2026, 9, 2, 8, 0),
                subjectUid: 'uid-math',
                subjectName: 'Matematika',
                cancelled: true, // cancelled -> must NOT be counted
              ),
              _makeLesson(
                uid: 'w1-3',
                start: DateTime(2026, 9, 3, 8, 0),
                subjectUid: 'uid-math',
                subjectName: 'Matematika',
              ),
            ];
          }
          if (key == '2026-09-07') {
            return [
              _makeLesson(
                uid: 'w2-1',
                start: DateTime(2026, 9, 7, 8, 0),
                subjectUid: 'uid-math',
                subjectName: 'Matematika',
              ),
              _makeLesson(
                uid: 'w2-2',
                start: DateTime(2026, 9, 9, 8, 0),
                subjectUid: 'uid-math',
                subjectName: 'Matematika',
              ),
              _makeLesson(
                uid: 'w2-3',
                start: DateTime(2026, 9, 11, 8, 0),
                subjectUid: 'uid-math',
                subjectName: 'Matematika',
              ),
            ];
          }
          if (key == '2026-09-14') {
            return [
              _makeLesson(
                uid: 'w3-1',
                start: DateTime(2026, 9, 14, 8, 0),
                subjectUid: 'uid-math',
                subjectName: 'Matematika',
              ),
              _makeLesson(
                uid: 'w3-2',
                start: DateTime(2026, 9, 16, 10, 0), // <= 12:00 -> counted!
                subjectUid: 'uid-math',
                subjectName: 'Matematika',
              ),
              _makeLesson(
                uid: 'w3-future',
                start: DateTime(2026, 9, 16, 14, 0), // > 12:00 -> NOT yet held!
                subjectUid: 'uid-math',
                subjectName: 'Matematika',
              ),
            ];
          }
          return const [];
        }

        final service = HeldLessonsService();
        final firstRun = await service.computeHeldLessons(
          session: session,
          schedule: schedule,
          fetchWeekLessons: fetchWeek,
          nowOverride: now,
        );
        // Week 1: 2 held (Sept 1 + Sept 3)
        // Week 2: 3 held (Sept 7, 9, 11)
        // Week 3: 2 held (Sept 14 + Sept 16 10:00) -> total = 7!
        expect(firstRun.bySubjectUid['uid-math'], 7);
        expect(fetchedRanges, containsAll(['2026-08-31', '2026-09-07', '2026-09-14']));

        // Second run: past completed weeks MUST come from cache; ONLY current week re-fetched!
        fetchedRanges.clear();
        final secondRun = await service.computeHeldLessons(
          session: session,
          schedule: schedule,
          fetchWeekLessons: fetchWeek,
          nowOverride: now,
        );
        expect(secondRun.bySubjectUid['uid-math'], 7);
        expect(fetchedRanges, ['2026-09-14']);

        // Absences (excused/unexcused/pending) are NEVER subtracted from totalHeldLessons
        final omissions = [
          _makeOmission(
            uid: 'om1',
            subjectUid: 'uid-math',
            subjectName: 'Matematika',
            date: DateTime(2026, 9, 1),
            state: OmissionState.excused,
          ),
          _makeOmission(
            uid: 'om2',
            subjectUid: 'uid-math',
            subjectName: 'Matematika',
            date: DateTime(2026, 9, 7),
            state: OmissionState.unexcused,
          ),
          _makeOmission(
            uid: 'om3',
            subjectUid: 'uid-math',
            subjectName: 'Matematika',
            date: DateTime(2026, 9, 14),
            state: OmissionState.pending,
          ),
        ];
        final groups = groupOmissionsBySubject(
          omissions,
          heldLessonsResult: secondRun,
        );
        expect(groups, hasLength(1));
        expect(groups.first.missedHours, 3);
        expect(groups.first.totalHeldLessons, 7);
        expect(groups.first.absencePercentage, closeTo((3 / 7) * 100.0, 0.01));
      },
    );
  });
}
