import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:tinta_naplo/providers/app_providers.dart';
import 'package:tinta_naplo/screens/more_screen.dart';
import 'package:tinta_naplo/screens/timetable_screen.dart';
import 'package:tinta_naplo/services/home_widget_sync_service.dart';
import 'package:tinta_naplo/services/kreta_client.dart';
import 'package:tinta_naplo/services/kreta_notification_service.dart';
import 'package:tinta_naplo/services/menetrend_service.dart';
import 'package:tinta_naplo/services/token_storage_service.dart';
import 'package:tinta_naplo/theme/oled_theme.dart';
import 'package:tinta_naplo/widgets/skeleton_shimmer.dart';

StoredSession _testSession({
  String instituteCode = 'klik-test-5',
  String userName = 'diak5',
}) =>
    StoredSession(
      accessToken: 'acc',
      refreshToken: 'ref',
      idToken: 'id',
      instituteCode: instituteCode,
      userName: userName,
      expiresAt: DateTime.now().add(const Duration(hours: 2)),
    );

Lesson _makeLesson({
  required String uid,
  required DateTime start,
  required String subjectName,
  String? subjectUid,
  int lessonNumber = 1,
  String? teacher = 'Eredeti Tanár',
  String? substituteTeacher,
  String? roomName = '204',
  String? theme,
  String stateName = 'Megtartott',
  String stateDesc = 'Megtartott',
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
      category: NameUidDesc(uid: 'cat', name: subjectName, description: ''),
      sortIndex: lessonNumber,
    ),
    lessonNumber: lessonNumber,
    lessonSeqNumber: lessonNumber,
    teacher: teacher,
    substituteTeacher: substituteTeacher,
    roomName: roomName,
    theme: theme,
    type: NameUidDesc(uid: 't', name: 'Tanora', description: 'Tanóra'),
    state: NameUidDesc(uid: 'st', name: stateName, description: stateDesc),
    canStudentEditHomework: false,
    isHomeworkComplete: false,
    attachments: const [],
    isDigitalLesson: false,
    digitalSupportDeviceTypeList: const [],
    createdAt: start,
    lastModifiedAt: start,
  );
}

Omission _makeOmission({
  required String uid,
  required String subjectUid,
  required String subjectName,
  required DateTime date,
  required int classNo,
  OmissionState state = OmissionState.excused,
  int? lateForMin,
}) {
  final start = DateTime(date.year, date.month, date.day, 7 + classNo, 0);
  final end = start.add(const Duration(minutes: 45));
  return Omission(
    uid: uid,
    subject: Subject(
      uid: subjectUid,
      name: subjectName,
      category: NameUidDesc(uid: 'cat', name: subjectName, description: ''),
      sortIndex: 0,
    ),
    lesson: OmittedLesson(start: start, end: end, classNo: classNo),
    date: date,
    teacher: 'Teszt Tanár',
    type: lateForMin != null
        ? NameUidDesc(uid: 'kes', name: 'Keses', description: 'Késés')
        : NameUidDesc(
            uid: 'hiany',
            name: 'OrarolValoHianyzas',
            description: 'Hiányzás',
          ),
    mode: NameUidDesc(uid: 'm', name: 'Tantargyi', description: 'Tanóra'),
    lateForMin: lateForMin,
    createdAt: start,
    state: state,
    proofType: state == OmissionState.excused
        ? NameUidDesc(uid: 'orv', name: 'Orvosi', description: 'Orvosi igazolás')
        : null,
  );
}

Widget _wrapWithProviders({
  required UserProfilePrefs prefs,
  required Widget home,
}) {
  final settings = SettingsProvider(initialPrefs: prefs);
  addTearDown(settings.dispose);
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

class _ControllableTimetableClient extends KretaClient {
  final Completer<List<Lesson>> completer;

  _ControllableTimetableClient(this.completer)
      : super(
          httpClient: MockClient((_) async => http.Response('[]', 200)),
          storage: const TokenStorageService(),
        );

  @override
  Future<List<Lesson>> fetchTimetableForRange(
    StoredSession session, {
    required DateTime from,
    required DateTime to,
  }) =>
      completer.future;

  @override
  Future<List<Omission>> fetchOmissions(StoredSession session) async =>
      const <Omission>[];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    AbsenceWeeklyFrequencyCache.clearMemoryForTesting();
  });

  group('Issue 1: Substitution Filtering, Null Sanitization & Deduplication', () {
    test('Lesson.fromJson sanitizes literal "null" and blank substitute teacher names', () {
      final base = <String, dynamic>{
        'Uid': 'lesson-json-1',
        'Datum': '2026-11-25T00:00:00Z',
        'Oraszam': 3,
        'KezdetIdopont': '2026-11-25T09:50:00Z',
        'VegIdopont': '2026-11-25T10:35:00Z',
        'Nev': 'Matematika',
        'Tantargy': {
          'Uid': 'sub_mat',
          'Nev': 'Matematika',
          'Kategoria': {'Uid': 'c', 'Nev': 'Matematika', 'Leiras': ''},
          'SortIndex': 1,
        },
        'TanarNeve': 'Kovács Béla',
        'TeremNeve': 'null',
        'Tipus': {'Uid': 't', 'Nev': 'Tanora', 'Leiras': 'Tanóra'},
        'Allapot': {'Uid': 'm', 'Nev': 'Megtartott', 'Leiras': 'Megtartott'},
        'Csatolmanyok': <dynamic>[],
        'IsTanuloHaziFeladatEnabled': false,
        'IsHaziFeladatMegoldva': false,
        'IsDigitalisOra': false,
        'Letrehozas': '2026-11-25T07:00:00Z',
        'UtolsoModositas': '2026-11-25T07:00:00Z',
      };

      final literalNull = Lesson.fromJson({...base, 'HelyettesTanarNeve': 'null'});
      expect(literalNull.substituteTeacher, isNull);
      expect(literalNull.roomName, isNull);
      expect(isLessonSubstituted(literalNull), isFalse);

      final spacedNull = Lesson.fromJson({...base, 'HelyettesTanarNeve': '  NULL  '});
      expect(spacedNull.substituteTeacher, isNull);
      expect(isLessonSubstituted(spacedNull), isFalse);

      final validSub = Lesson.fromJson({
        ...base,
        'HelyettesTanarNeve': 'Szabó Anna',
        'TeremNeve': '204',
      });
      expect(validSub.substituteTeacher, 'Szabó Anna');
      expect(validSub.roomName, '204');
      expect(isLessonSubstituted(validSub), isTrue);
    });

    test('isLessonSubstituted rejects null/blank/same teacher and cancelled lessons', () {
      final t = DateTime(2026, 11, 25, 8, 0);

      for (final invalid in [null, '', '   ', 'null', 'NULL', 'undefined', '-', '—', 'N/A']) {
        final lesson = _makeLesson(
          uid: 'l-invalid-$invalid',
          start: t,
          subjectName: 'Fizika',
          teacher: 'Nagy Gábor',
          substituteTeacher: invalid,
        );
        expect(validSubstituteTeacherForLesson(lesson), isNull);
        expect(isLessonSubstituted(lesson), isFalse);
      }

      // Same teacher as original (case-insensitive) -> NOT a substitution
      final sameTeacher = _makeLesson(
        uid: 'l-same',
        start: t,
        subjectName: 'Fizika',
        teacher: 'Nagy Gábor',
        substituteTeacher: '  nagy gábor ',
      );
      expect(isLessonSubstituted(sameTeacher), isFalse);

      // Cancelled lesson must NEVER be reported as substitution
      final cancelledWithSub = _makeLesson(
        uid: 'l-cancel-sub',
        start: t,
        subjectName: 'Fizika',
        teacher: 'Nagy Gábor',
        substituteTeacher: 'Kiss Anna',
        stateName: 'Elmaradt',
        stateDesc: 'Elmaradt',
      );
      expect(isLessonCancelled(cancelledWithSub), isTrue);
      expect(isLessonSubstituted(cancelledWithSub), isFalse);

      // Explicit substitution flag with valid room change -> true
      final explicitWithRoom = _makeLesson(
        uid: 'l-flag-room',
        start: t,
        subjectName: 'Fizika',
        teacher: 'Nagy Gábor',
        substituteTeacher: null,
        roomName: 'Lab-2',
        stateName: 'Helyettesitett',
        stateDesc: 'Helyettesítés',
      );
      expect(isLessonSubstituted(explicitWithRoom), isTrue);

      // Explicit substitution flag with NO valid change details -> false
      final explicitNoDetails = _makeLesson(
        uid: 'l-flag-empty',
        start: t,
        subjectName: 'Fizika',
        teacher: 'Nagy Gábor',
        substituteTeacher: null,
        roomName: 'null',
        theme: '',
        stateName: 'Helyettesitett',
        stateDesc: 'Helyettesítés',
      );
      expect(isLessonSubstituted(explicitNoDetails), isFalse);
    });

    test('renderTemplate never outputs literal "null" and strips empty labels cleanly', () {
      final rendered = KretaNotificationService.renderTemplate(
        '{lesson_number}. óra • Helyettesítő: {substitute_teacher} • Terem: {room}',
        const {
          '{lesson_number}': '3',
          '{substitute_teacher}': 'null',
          '{room}': '204',
        },
      );
      expect(rendered, '3. óra • Terem: 204');
      expect(rendered.toLowerCase(), isNot(contains('null')));
      expect(rendered, isNot(contains('Helyettesítő:')));

      final allBlank = KretaNotificationService.renderTemplate(
        'Helyettesítő: {substitute_teacher} • Terem: {room}',
        const {
          '{substitute_teacher}': 'null',
          '{room}': 'undefined',
        },
      );
      expect(allBlank, isEmpty);
    });

    test('processDashboardDiff suppresses false substitutions, uses "Elmaradt óra" fallback, and deduplicates by changeHash', () async {
      const channel = MethodChannel('test_kreta_notifs_bug1');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => true);
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final service = KretaNotificationService(channel: channel);
      // Configure cancelled lesson body template to only empty placeholders so fallback fires.
      final cfg = KretaNotificationConfig.defaults().withCategory(
        KretaNotificationCategory.cancelledLesson,
        const NotificationCategoryConfig(
          enabled: true,
          titleTemplate: 'Elmaradó óra: {subject}',
          bodyTemplate: 'Terem: {room}',
        ),
      );
      await service.saveConfig(cfg);

      final session = _testSession();
      final day = DateTime(2026, 11, 25, 8, 0);

      // Baseline sync with normal lessons
      final base = DashboardData(
        student: null,
        todaysLessons: [
          _makeLesson(
            uid: 'l-1',
            start: day,
            subjectName: 'Matematika',
            lessonNumber: 1,
            substituteTeacher: null,
          ),
        ],
        allGrades: const [],
        latestGrades: const [],
        homeworks: const [],
        tests: const [],
        activeSession: session,
      );
      final testNow = day.subtract(const Duration(hours: 1));
      expect(
        await service.processDashboardDiff(dashboard: base, nowOverride: testNow),
        isEmpty,
      );

      // Sync with bogus "null" substitute, same-teacher substitute, and blank substitute -> 0 notifications
      final falseSubs = DashboardData(
        student: null,
        todaysLessons: [
          _makeLesson(
            uid: 'l-1',
            start: day,
            subjectName: 'Matematika',
            lessonNumber: 1,
            substituteTeacher: 'null',
          ),
          _makeLesson(
            uid: 'l-2',
            start: day.add(const Duration(minutes: 55)),
            subjectName: 'Fizika',
            lessonNumber: 2,
            teacher: 'Eredeti Tanár',
            substituteTeacher: 'Eredeti Tanár',
          ),
          _makeLesson(
            uid: 'l-3',
            start: day.add(const Duration(minutes: 110)),
            subjectName: 'Angol',
            lessonNumber: 3,
            substituteTeacher: '   ',
          ),
        ],
        allGrades: const [],
        latestGrades: const [],
        homeworks: const [],
        tests: const [],
        activeSession: session,
      );
      expect(
        await service.processDashboardDiff(
          dashboard: falseSubs,
          nowOverride: testNow,
        ),
        isEmpty,
      );

      // Cancelled lesson with substituteTeacher: "null" & room: "null" -> triggers cancelledLesson with "Elmaradt óra"
      final cancelledDash = DashboardData(
        student: null,
        todaysLessons: [
          _makeLesson(
            uid: 'l-1',
            start: day,
            subjectName: 'Matematika',
            lessonNumber: 1,
            substituteTeacher: 'null',
            roomName: 'null',
            stateName: 'elmaradt',
            stateDesc: 'Elmaradt',
          ),
        ],
        allGrades: const [],
        latestGrades: const [],
        homeworks: const [],
        tests: const [],
        activeSession: session,
      );
      final cancelAlerts = await service.processDashboardDiff(
        dashboard: cancelledDash,
        nowOverride: testNow,
      );
      expect(cancelAlerts, hasLength(1));
      expect(cancelAlerts.single.category, KretaNotificationCategory.cancelledLesson);
      expect(cancelAlerts.single.body, 'Elmaradt óra');
      expect(cancelAlerts.single.title.toLowerCase(), isNot(contains('null')));
      expect(cancelAlerts.single.body.toLowerCase(), isNot(contains('null')));

      // Real substitution fires once, then deduplicates identically, then fires again if changeHash changes
      final subLessonV1 = _makeLesson(
        uid: 'l-2',
        start: day.add(const Duration(minutes: 55)),
        subjectName: 'Fizika',
        lessonNumber: 2,
        substituteTeacher: 'Kiss Éva',
        roomName: '108',
      );
      final subDashV1 = DashboardData(
        student: null,
        todaysLessons: [subLessonV1],
        allGrades: const [],
        latestGrades: const [],
        homeworks: const [],
        tests: const [],
        activeSession: session,
      );
      final firstSubAlerts = await service.processDashboardDiff(
        dashboard: subDashV1,
        nowOverride: testNow,
      );
      expect(firstSubAlerts, hasLength(1));
      expect(firstSubAlerts.single.category, KretaNotificationCategory.substitution);
      expect(firstSubAlerts.single.body, contains('Kiss Éva'));

      // Unchanged lesson -> 0 notifications
      expect(
        await service.processDashboardDiff(
          dashboard: subDashV1,
          nowOverride: testNow,
        ),
        isEmpty,
      );

      // Room changes -> new changeHash -> fires once
      final subLessonV2 = _makeLesson(
        uid: 'l-2',
        start: day.add(const Duration(minutes: 55)),
        subjectName: 'Fizika',
        lessonNumber: 2,
        substituteTeacher: 'Kiss Éva',
        roomName: '305',
      );
      expect(
        KretaNotificationService.substitutionDedupeKey(subLessonV1),
        isNot(KretaNotificationService.substitutionDedupeKey(subLessonV2)),
      );
      final changedSubDash = DashboardData(
        student: null,
        todaysLessons: [subLessonV2],
        allGrades: const [],
        latestGrades: const [],
        homeworks: const [],
        tests: const [],
        activeSession: session,
      );
      final secondSubAlerts = await service.processDashboardDiff(
        dashboard: changedSubDash,
        nowOverride: testNow,
      );
      expect(secondSubAlerts, hasLength(1));
      expect(secondSubAlerts.single.category, KretaNotificationCategory.substitution);
      expect(secondSubAlerts.single.body, contains('305'));
    });
  });

  group('Issue 2: Timetable Ghost Skeleton Cards', () {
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
        'TimetableScreen renders ghost skeleton cards instead of CircularProgressIndicator (${entry.key})',
        (tester) async {
          final completer = Completer<List<Lesson>>();
          final client = _ControllableTimetableClient(completer);

          await tester.pumpWidget(
            _wrapWithProviders(
              prefs: entry.value,
              home: Scaffold(
                body: TimetableScreen(
                  session: _testSession(),
                  kretaClient: client,
                  initialTodaysLessons: const <Lesson>[],
                  prefs: entry.value,
                  onPrefsChanged: (_) {},
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 100));

          expect(find.byType(CircularProgressIndicator), findsNothing);
          expect(find.byType(TimetableSkeletonList), findsOneWidget);
          expect(
            find.byKey(const ValueKey<String>('timetable-skeleton-card-0')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey<String>('timetable-skeleton-card-5')),
            findsOneWidget,
          );

          // Resolve fetch -> skeleton disappears cleanly
          final today = DateTime.now();
          completer.complete([
            _makeLesson(
              uid: 'loaded-1',
              start: DateTime(today.year, today.month, today.day, 8, 0),
              subjectName: 'Biológia',
              lessonNumber: 1,
            ),
          ]);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 250));

          expect(find.byType(TimetableSkeletonList), findsNothing);
          expect(find.byType(CircularProgressIndicator), findsNothing);
        },
      );
    }
  });

  group('Issue 3: Absence Subject Grouping & Strict Date+Period Enrichment', () {
    test('Omission.fromJson falls back to unknownSubjectName when Tantargy is null', () {
      final om = Omission.fromJson({
        'Uid': 'om-null-subj',
        'Tantargy': null,
        'Ora': {
          'KezdoDatum': '2026-10-12T07:00:00Z',
          'VegDatum': '2026-10-12T07:45:00Z',
          'Oraszam': 1,
        },
        'Datum': '2026-10-12T00:00:00Z',
        'RogzitoTanarNeve': 'Kovács Péter',
        'Tipus': {'Uid': 'h', 'Nev': 'Hianyzas', 'Leiras': 'Hiányzás'},
        'KeszitesDatuma': '2026-10-12T08:00:00Z',
        'IgazolasAllapota': 'Igazolt',
      });
      expect(om.subject.uid, isEmpty);
      expect(om.subject.name, Omission.unknownSubjectName);
      expect(resolveOmissionSubjectGroupKey(om), kUnknownAbsenceSubjectKey);
      expect(resolveOmissionSubjectDisplayName(om), kUnknownAbsenceSubjectName);
    });

    test('groupOmissionsBySubject groups strictly by Tantargy.Uid / normalized Nev and never dumps into Osztályfőnöki', () {
      // Reference timetable has Osztályfőnöki in period 1 & 2 on Monday 2026-11-23.
      final refLessons = <Lesson>[
        _makeLesson(
          uid: 'ref-ofo-1',
          start: DateTime(2026, 11, 23, 8, 0),
          subjectName: 'Osztályfőnöki',
          subjectUid: 'uid-ofo',
          lessonNumber: 1,
        ),
        _makeLesson(
          uid: 'ref-ofo-2',
          start: DateTime(2026, 11, 23, 8, 55),
          subjectName: 'Osztályfőnöki',
          subjectUid: 'uid-ofo',
          lessonNumber: 2,
        ),
      ];

      final omissions = <Omission>[
        // Period 1 & 2 absences on a DIFFERENT day with genuine null/missing Tantargy
        _makeOmission(
          uid: 'om-unk-1',
          subjectUid: '',
          subjectName: '',
          date: DateTime(2026, 10, 14),
          classNo: 1,
        ),
        _makeOmission(
          uid: 'om-unk-2',
          subjectUid: '',
          subjectName: 'Tanóra',
          date: DateTime(2026, 10, 14),
          classNo: 2,
        ),
        // Two Matematika absences sharing the same Tantargy.Uid
        _makeOmission(
          uid: 'om-mat-1',
          subjectUid: 'UID-MAT-1',
          subjectName: 'Matematika',
          date: DateTime(2026, 10, 15),
          classNo: 1,
        ),
        _makeOmission(
          uid: 'om-mat-2',
          subjectUid: 'uid-mat-1',
          subjectName: 'matematika',
          date: DateTime(2026, 10, 16),
          classNo: 2,
        ),
        // Two Fizika absences without Uid, grouped by normalized Nev
        _makeOmission(
          uid: 'om-fiz-1',
          subjectUid: '',
          subjectName: 'Fizika',
          date: DateTime(2026, 10, 15),
          classNo: 3,
        ),
        _makeOmission(
          uid: 'om-fiz-2',
          subjectUid: '',
          subjectName: '  fizika  ',
          date: DateTime(2026, 10, 16),
          classNo: 4,
        ),
      ];

      final groups = groupOmissionsBySubject(
        omissions,
        referenceLessons: refLessons,
        referenceDate: DateTime(2026, 11, 25),
      );

      final names = groups.map((g) => g.subjectName).toSet();
      expect(names, isNot(contains('Osztályfőnöki')));
      expect(
        names,
        containsAll(<String>[
          'Matematika',
          'Fizika',
          kUnknownAbsenceSubjectName,
        ]),
      );

      final unknownGroup =
          groups.firstWhere((g) => g.subjectName == kUnknownAbsenceSubjectName);
      expect(unknownGroup.missedHours, 2);

      final matGroup = groups.firstWhere((g) => g.subjectName == 'Matematika');
      expect(matGroup.missedHours, 2);

      final fizGroup = groups.firstWhere((g) => g.subjectName == 'Fizika');
      expect(fizGroup.missedHours, 2);
    });

    test('enrichAbsenceWithTimetable matches strictly on BOTH exact date (yyyy-MM-dd) AND Oraszam', () {
      final omission = _makeOmission(
        uid: 'om-exact',
        subjectUid: 'sub-mat',
        subjectName: 'Matematika',
        date: DateTime(2026, 11, 18),
        classNo: 2,
      );

      // Different date, same Oraszam -> MUST NOT match
      final wrongDateLesson = _makeLesson(
        uid: 'l-wrong-date',
        start: DateTime(2026, 11, 19, 8, 55),
        subjectName: 'Osztályfőnöki',
        subjectUid: 'sub-ofo',
        lessonNumber: 2,
        roomName: '999',
      );
      expect(enrichAbsenceWithTimetable(omission, [wrongDateLesson]), isNull);

      // Exact date AND Oraszam -> matches room & start/end
      final exactLesson = _makeLesson(
        uid: 'l-exact',
        start: DateTime(2026, 11, 18, 8, 55),
        subjectName: 'Matematika',
        subjectUid: 'sub-mat',
        lessonNumber: 2,
        roomName: 'B-204',
      );
      final meta = enrichAbsenceWithTimetable(
        omission,
        [wrongDateLesson, exactLesson],
      );
      expect(meta, isNotNull);
      expect(meta!.roomName, 'B-204');
      expect(meta.start.hour, 8);
      expect(meta.start.minute, 55);
    });

    test('findOmissionForLesson and mergeDayTimetableWithOmissions reject cross-date and cross-subject mismatches', () {
      final lessonNov18 = _makeLesson(
        uid: 'l-nov18-p1',
        start: DateTime(2026, 11, 18, 8, 0),
        subjectName: 'Osztályfőnöki',
        subjectUid: 'sub-ofo',
        lessonNumber: 1,
      );
      final mathOmissionNov18 = _makeOmission(
        uid: 'om-mat-nov18',
        subjectUid: 'sub-mat',
        subjectName: 'Matematika',
        date: DateTime(2026, 11, 18),
        classNo: 1,
      );
      final ofoOmissionNov19 = _makeOmission(
        uid: 'om-ofo-nov19',
        subjectUid: 'sub-ofo',
        subjectName: 'Osztályfőnöki',
        date: DateTime(2026, 11, 19),
        classNo: 1,
      );

      // Conflicting explicit subject on same date+period -> null
      expect(
        KretaClient.findOmissionForLesson(lessonNov18, [mathOmissionNov18]),
        isNull,
      );
      // Same subject on different date -> null
      expect(
        KretaClient.findOmissionForLesson(lessonNov18, [ofoOmissionNov19]),
        isNull,
      );

      // mergeDayTimetableWithOmissions keeps conflicting subject separate instead of folding into Osztályfőnöki
      final merged = mergeDayTimetableWithOmissions(
        day: DateTime(2026, 11, 18),
        dayLessons: [lessonNov18],
        omissions: [mathOmissionNov18, ofoOmissionNov19],
        prefs: const UserProfilePrefs(),
      );
      expect(merged.any((e) => e.subjectName == 'Osztályfőnöki' && e.omission == null), isTrue);
      expect(merged.any((e) => e.subjectName == 'Matematika' && e.omission?.uid == 'om-mat-nov18'), isTrue);
      expect(merged.any((e) => e.omission?.uid == 'om-ofo-nov19'), isFalse);
    });
  });

  group('Issue 4: Live Activity Sync Preservation & Null Sanitization', () {
    test('syncPreferencesWithCachedLessons preserves existing persisted native lessons when cache is empty', () async {
      final calls = <MethodCall>[];
      const channel = MethodChannel('test_live_activity_preserve');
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
      final prefs = const UserProfilePrefs().withLiveActivityEnabled(true);

      final ok = await service.syncPreferencesWithCachedLessons(prefs: prefs);
      expect(ok, isTrue);
      expect(calls, hasLength(1));
      expect(calls.single.method, 'syncTimetableData');
      final args = calls.single.arguments as Map<Object?, Object?>;
      expect(args['liveActivityEnabled'], isTrue);
      expect(args['preserveExistingLessonsIfEmpty'], isTrue);
    });

    test('syncFromLessons ignores literal "null" substitute teacher', () async {
      final calls = <MethodCall>[];
      const channel = MethodChannel('test_live_activity_null_sub');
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
      final now = DateTime(2026, 11, 25, 8, 10);
      final lesson = _makeLesson(
        uid: 'l-now',
        start: DateTime(2026, 11, 25, 8, 0),
        subjectName: 'Történelem',
        teacher: 'Kovács Béla',
        substituteTeacher: 'null',
        roomName: '105',
      );
      await service.syncFromLessons(
        [lesson],
        prefs: const UserProfilePrefs().withLiveActivityEnabled(true),
        nowOverride: now,
      );

      final args = calls.single.arguments as Map<Object?, Object?>;
      final decoded =
          jsonDecode(args['timetableJson'] as String) as Map<String, dynamic>;
      final lessons =
          (decoded['lessons'] as List<dynamic>).cast<Map<String, dynamic>>();
      expect(lessons, hasLength(1));
      expect(lessons.single['substituted'], isFalse);
      expect(lessons.single['teacher'], 'Kovács Béla');
    });
  });

  group('Issue 5: Absences Tab Denominator Stability & Horizontal Layout', () {
    test('KretaClient.getAllCachedTimetableLessons reads account-scoped cached lessons', () async {
      final session = _testSession(instituteCode: 'klik-acc', userName: 'peti');
      final monday = DateTime(2026, 11, 23);
      final responseLessons = [
        for (int d = 0; d < 5; d++)
          {
            'Uid': 'cached-$d',
            'Datum': DateTime(2026, 11, 23 + d).toIso8601String(),
            'Oraszam': 1,
            'KezdetIdopont': DateTime(2026, 11, 23 + d, 8, 0).toUtc().toIso8601String(),
            'VegIdopont': DateTime(2026, 11, 23 + d, 8, 45).toUtc().toIso8601String(),
            'Nev': 'Matematika',
            'Tantargy': {
              'Uid': 'sub_mat',
              'Nev': 'Matematika',
              'Kategoria': {'Uid': 'c', 'Nev': 'Matematika', 'Leiras': ''},
              'SortIndex': 1,
            },
            'TanarNeve': 'Tanár',
            'TeremNeve': '101',
            'Tipus': {'Uid': 't', 'Nev': 'Tanora', 'Leiras': 'Tanóra'},
            'Allapot': {'Uid': 'm', 'Nev': 'Megtartott', 'Leiras': 'Megtartott'},
            'Csatolmanyok': <dynamic>[],
            'IsTanuloHaziFeladatEnabled': false,
            'IsHaziFeladatMegoldva': false,
            'IsDigitalisOra': false,
            'Letrehozas': DateTime(2026, 11, 23).toUtc().toIso8601String(),
            'UtolsoModositas': DateTime(2026, 11, 23).toUtc().toIso8601String(),
          },
      ];

      final client = KretaClient(
        httpClient: MockClient(
          (_) async => http.Response.bytes(
            utf8.encode(jsonEncode(responseLessons)),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          ),
        ),
        storage: const TokenStorageService(),
      );

      await client.fetchTimetableForRange(
        session,
        from: monday,
        to: monday.add(const Duration(days: 4)),
      );

      final cached = client.getAllCachedTimetableLessons(session);
      expect(cached, hasLength(5));
      expect(AbsenceWeeklyFrequencyCache.countSampledSchoolWeekdays(cached), 5);

      // Compute & persist frequencies
      final freqs = await AbsenceWeeklyFrequencyCache.recordFromLessons(
        session,
        cached,
      );
      expect(freqs, isNotNull);
      expect(freqs!['uid:sub_mat'], closeTo(5.0, 0.01));

      AbsenceWeeklyFrequencyCache.clearMemoryForTesting();
      final reloaded = await AbsenceWeeklyFrequencyCache.loadPersisted(session);
      expect(reloaded, isNotNull);
      expect(reloaded!['uid:sub_mat'], closeTo(5.0, 0.01));
    });

    testWidgets(
      'MoreScreen holds SubjectAbsenceSkeletonList until full week denominators arrive and renders 5 stat pills cleanly on narrow width',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final completer = Completer<List<Lesson>>();
        final client = _ControllableTimetableClient(completer);
        const prefs = UserProfilePrefs(liquidGlassEnabled: false);
        final session = _testSession();

        final omissions = <Omission>[
          for (int i = 0; i < 6; i++)
            _makeOmission(
              uid: 'om-mat-$i',
              subjectUid: 'sub_mat',
              subjectName: 'Matematika',
              date: DateTime(2026, 10, 5 + i),
              classNo: 1,
              state: i == 0
                  ? OmissionState.pending
                  : (i == 1 ? OmissionState.unexcused : OmissionState.excused),
            ),
          _makeOmission(
            uid: 'om-late',
            subjectUid: 'sub_mat',
            subjectName: 'Matematika',
            date: DateTime(2026, 10, 20),
            classNo: 2,
            state: OmissionState.excused,
            lateForMin: 12,
          ),
        ];

        await tester.pumpWidget(
          _wrapWithProviders(
            prefs: prefs,
            home: Scaffold(
              body: MoreScreen(
                session: session,
                student: null,
                kretaClient: client,
                initialOmissions: omissions,
                prefs: prefs,
                onPrefsChanged: (_) {},
                onLogout: () {},
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        // While Mon–Fri timetable fetch is in-flight, skeleton holds the subject card slot
        // so partial denominators never flash/jump.
        expect(find.byType(SubjectAbsenceSkeletonList), findsOneWidget);
        expect(find.text('Matematika'), findsNothing);
        expect(tester.takeException(), isNull);

        // Complete with a full 5-day week containing 5 Matematika lessons/week
        final fullWeek = <Lesson>[
          for (int d = 0; d < 5; d++)
            _makeLesson(
              uid: 'wk-mat-$d',
              start: DateTime(2026, 11, 23 + d, 8, 0),
              subjectName: 'Matematika',
              subjectUid: 'sub_mat',
              lessonNumber: 1,
            ),
        ];
        completer.complete(fullWeek);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.byType(SubjectAbsenceSkeletonList), findsNothing);
        expect(find.text('Matematika'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
