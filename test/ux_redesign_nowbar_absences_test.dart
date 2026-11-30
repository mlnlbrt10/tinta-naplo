import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:tinta_naplo/providers/app_providers.dart';
import 'package:tinta_naplo/screens/home_screen.dart';
import 'package:tinta_naplo/screens/more_screen.dart';
import 'package:tinta_naplo/screens/school_year_schedule_screen.dart';
import 'package:tinta_naplo/services/demo_data_service.dart';
import 'package:tinta_naplo/services/kreta_client.dart';
import 'package:tinta_naplo/services/menetrend_service.dart';
import 'package:tinta_naplo/services/school_year_schedule_service.dart';
import 'package:tinta_naplo/services/token_storage_service.dart';
import 'package:tinta_naplo/theme/oled_theme.dart';
import 'package:tinta_naplo/utils/greeting_utils.dart';
import 'package:tinta_naplo/widgets/animation_helpers.dart';
import 'package:tinta_naplo/widgets/christmas_snowfall_overlay.dart';
import 'package:tinta_naplo/widgets/frosted_inspection_modal.dart';
import 'package:tinta_naplo/widgets/tinta_pull_to_refresh.dart';

class _StubHomeKretaClient extends KretaClient {
  final DashboardData data;
  _StubHomeKretaClient(this.data);

  @override
  Future<DashboardData> fetchDashboardData(
    StoredSession session, {
    DateTime? date,
    bool forceRefresh = false,
  }) async =>
      data;

  @override
  Future<List<Omission>> fetchOmissions(
    StoredSession session, {
    DateTime? from,
    DateTime? to,
  }) async =>
      const <Omission>[];

  @override
  Future<List<KretaMessage>> fetchMessages(
    StoredSession session, {
    bool sent = false,
  }) async =>
      const <KretaMessage>[];
}

StoredSession _testSession() => StoredSession(
      accessToken: 'acc',
      refreshToken: 'ref',
      idToken: 'id',
      instituteCode: 'klik-test',
      userName: 'tesztdiak',
      expiresAt: DateTime.now().add(const Duration(hours: 2)),
    );

Lesson _makeLesson({
  required String uid,
  required DateTime start,
  required String subjectName,
  String? subjectUid,
  int period = 1,
  bool cancelled = false,
}) {
  final dayIso = '${start.toIso8601String().split('T').first}T00:00:00Z';
  final end = start.add(const Duration(minutes: 45));
  final stateName = cancelled ? 'Elmaradt' : 'Megtartott';
  return Lesson(
    uid: uid,
    date: dayIso,
    start: start,
    end: end,
    name: subjectName,
    subject: Subject(
      uid: subjectUid ?? 'sub_${subjectName.toLowerCase()}',
      name: subjectName,
      category: NameUidDesc(uid: 'k', name: 'Altalanos', description: 'Általános'),
      sortIndex: period,
    ),
    lessonNumber: period,
    lessonSeqNumber: period,
    teacher: 'Teszt Tanár',
    roomName: '101',
    type: NameUidDesc(uid: 't', name: 'Tanora', description: 'Tanóra'),
    state: NameUidDesc(
      uid: cancelled ? 'elmaradt' : 'megtartott',
      name: stateName,
      description: stateName,
    ),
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
  required String subjectName,
  String? subjectUid,
  required DateTime date,
  int classNo = 1,
  OmissionState state = OmissionState.excused,
}) {
  final stateStr = switch (state) {
    OmissionState.excused => 'Igazolt',
    OmissionState.unexcused => 'Igazolatlan',
    _ => 'Igazolando',
  };
  return Omission.fromJson({
    'Uid': uid,
    'Datum': date.toUtc().toIso8601String(),
    'Ora': {
      'Oraszam': classNo,
      'KezdoDatum': date.toUtc().toIso8601String(),
      'VegDatum': date.add(const Duration(minutes: 45)).toUtc().toIso8601String(),
    },
    'Tantargy': {
      'Uid': subjectUid ?? 'sub_${subjectName.toLowerCase()}',
      'Nev': subjectName,
      'Kategoria': {'Uid': 'k', 'Nev': 'Altalanos', 'Leiras': 'Általános'},
    },
    'RogzitoTanarNeve': 'Teszt Tanár',
    'Tipus': {'Uid': 'h', 'Nev': 'Hianyzas', 'Leiras': 'Hiányzás'},
    'KeszitesDatuma': date.toUtc().toIso8601String(),
    'IgazolasAllapota': stateStr,
  });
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    AbsenceWeeklyFrequencyCache.clearMemoryForTesting();
  });

  group('1 & 4. TintaPullToRefresh & Bouncy Tanév rendje', () {
    testWidgets(
      'TintaPullToRefresh shows custom capsule, triggers onRefresh only past displacement, and retracts cleanly',
      (tester) async {
        var refreshCount = 0;
        final refreshCompleter = Completer<void>();

        await tester.pumpWidget(
          _wrapWithProviders(
            prefs: const UserProfilePrefs(liquidGlassEnabled: true),
            home: Scaffold(
              body: TintaPullToRefresh(
                displacement: 64.0,
                edgeOffset: 8.0,
                onRefresh: () {
                  refreshCount++;
                  return refreshCompleter.future;
                },
                child: ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  itemCount: 25,
                  itemBuilder: (_, idx) => ListTile(title: Text('Elem $idx')),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // At rest, capsule is hidden (zero paint overhead during normal scrolling).
        expect(
          find.byKey(const ValueKey<String>('tinta-pull-to-refresh-capsule')),
          findsNothing,
        );

        // Short pull (below 64px displacement) reveals capsule with pull prompt,
        // but releasing does NOT trigger refresh.
        final listCenter = tester.getCenter(find.byType(ListView));
        final shortGesture = await tester.startGesture(listCenter);
        await shortGesture.moveBy(const Offset(0, 40));
        await tester.pump(const Duration(milliseconds: 16));
        expect(
          find.byKey(const ValueKey<String>('tinta-pull-to-refresh-capsule')),
          findsOneWidget,
        );
        expect(find.text('Húzd le a frissítéshez'), findsOneWidget);

        await shortGesture.up();
        await tester.pumpAndSettle();
        expect(refreshCount, 0);
        expect(
          find.byKey(const ValueKey<String>('tinta-pull-to-refresh-capsule')),
          findsNothing,
        );

        // Deliberate deep pull past 64px transitions to armed state and refreshes on release.
        final deepGesture = await tester.startGesture(listCenter);
        for (int i = 0; i < 10; i++) {
          await deepGesture.moveBy(const Offset(0, 32));
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(find.text('Engedd el a frissítéshez'), findsOneWidget);

        await deepGesture.up();
        await tester.pump(const Duration(milliseconds: 32));
        expect(refreshCount, 1);
        expect(find.text('Frissítés...'), findsOneWidget);

        // Complete refresh: capsule smoothly retracts and animation stops cleanly.
        refreshCompleter.complete();
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('tinta-pull-to-refresh-capsule')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'SchoolYearScheduleScreen matches Főoldal bouncy/stretchy scroll physics with custom TintaPullToRefresh',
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
            prefs: const UserProfilePrefs(liquidGlassEnabled: true),
            home: SchoolYearScheduleScreen(
              student: null,
              instituteCode: 'klik-bouncy',
              prefs: const UserProfilePrefs(liquidGlassEnabled: true),
              scheduleService: service,
              clock: () => DateTime(2026, 11, 20),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(RefreshIndicator), findsNothing);
        expect(find.byType(VerticalScrollEdgeFades), findsOneWidget);
        expect(find.byType(ElasticOverscrollStretchWrapper), findsOneWidget);

        final pullRefresh = tester.widget<TintaPullToRefresh>(
          find.byKey(const ValueKey<String>('school-year-refresh-indicator')),
        );
        expect(pullRefresh.displacement, greaterThanOrEqualTo(64.0));

        final scrollView = tester.widget<CustomScrollView>(
          find.byKey(const ValueKey<String>('school-year-scroll-view')),
        );
        expect(scrollView.physics, isA<AlwaysScrollableScrollPhysics>());
        expect(
          (scrollView.physics as AlwaysScrollableScrollPhysics).parent,
          isA<BouncingScrollPhysics>(),
        );
      },
    );
  });

  group('2. Absurd Hungarian Fun Facts Rewrite', () {
    testWidgets(
      'useless_fun_facts.json contains 50+ unique absurd Hungarian jokes and zero legacy dry trivia',
      (tester) async {
        final raw = (await tester.runAsync(
          () => rootBundle.loadString(GreetingUtils.funFactsAssetPath),
        ))!;
        final facts = (jsonDecode(raw) as List<dynamic>).cast<String>();

        expect(facts.length, greaterThanOrEqualTo(50));
        expect(
          facts,
          contains(
            'A Wi-Fi jel 40%-kal gyorsabb, ha ferdén tartod a telefont a pad alatt.',
          ),
        );
        expect(
          facts,
          contains(
            'Tudtad? Ha nem nézel rá a hiányzásaidra, jogilag nem is léteznek.',
          ),
        );
        expect(
          facts,
          contains(
            'A reggeli első óra igazából csak egy kollektív hallucináció.',
          ),
        );
        expect(
          facts,
          contains(
            'Statisztikailag a kávé 90%-a csak azért létezik, hogy ne legyél bűnöző reggel 7-kor.',
          ),
        );

        // Verify dry encyclopedic trivia was completely removed.
        for (final fact in facts) {
          expect(fact.trim().length, lessThanOrEqualTo(120));
          expect(fact.toLowerCase(), isNot(contains('polipoknak három')));
          expect(fact.toLowerCase(), isNot(contains('méz sosem romlik meg')));
        }
      },
    );
  });

  group('3. Accurate Held-Lesson Totals & Redesigned Absences Card', () {
    test(
      'computeActualHeldLessonsBySubject excludes cancelled & future lessons, subtracts Tanév rendje breaks, and handles A/B alternating weeks',
      () {
        // School year 2026/2027 starts Tuesday 2026-09-01.
        // Build 2 complete weeks (Week A: Sept 7–11, Week B: Sept 14–18):
        // - Matematika: every Mon/Wed/Fri (3/week, both A and B weeks)
        // - Digitális kultúra: ONLY on A-week Mondays (0.5/week!)
        // - Include 1 cancelled Matematika on Sept 11 (must NOT be counted)
        // - Include 1 future Matematika at 14:00 on ref day Sept 18 10:00 (must NOT be counted)
        final lessons = <Lesson>[
          // Week 0 partial (Sept 1–4): exact coverage of Tue-Fri
          _makeLesson(
            uid: 'w0-wed-mat',
            start: DateTime(2026, 9, 2, 8, 0),
            subjectName: 'Matematika',
            subjectUid: 'uid-mat',
          ),
          _makeLesson(
            uid: 'w0-fri-mat',
            start: DateTime(2026, 9, 4, 8, 0),
            subjectName: 'Matematika',
            subjectUid: 'uid-mat',
          ),
          // Week 1 (parity 1, Sept 7–11): Mon, Wed, Fri (Fri cancelled)
          _makeLesson(
            uid: 'w1-mon-mat',
            start: DateTime(2026, 9, 7, 8, 0),
            subjectName: 'Matematika',
            subjectUid: 'uid-mat',
          ),
          _makeLesson(
            uid: 'w1-mon-dig',
            start: DateTime(2026, 9, 7, 9, 0),
            subjectName: 'Digitális kultúra',
            subjectUid: 'uid-dig',
            period: 2,
          ),
          _makeLesson(
            uid: 'w1-tue-iro',
            start: DateTime(2026, 9, 8, 8, 0),
            subjectName: 'Irodalom',
            subjectUid: 'uid-iro',
          ),
          _makeLesson(
            uid: 'w1-wed-mat',
            start: DateTime(2026, 9, 9, 8, 0),
            subjectName: 'Matematika',
            subjectUid: 'uid-mat',
          ),
          _makeLesson(
            uid: 'w1-thu-iro',
            start: DateTime(2026, 9, 10, 8, 0),
            subjectName: 'Irodalom',
            subjectUid: 'uid-iro',
          ),
          _makeLesson(
            uid: 'w1-fri-mat-cancelled',
            start: DateTime(2026, 9, 11, 8, 0),
            subjectName: 'Matematika',
            subjectUid: 'uid-mat',
            cancelled: true,
          ),
          // Week 2 (parity 0, Sept 14–18): NO Digitális kultúra on Mon (B-week!)
          _makeLesson(
            uid: 'w2-mon-mat',
            start: DateTime(2026, 9, 14, 8, 0),
            subjectName: 'Matematika',
            subjectUid: 'uid-mat',
          ),
          _makeLesson(
            uid: 'w2-tue-iro',
            start: DateTime(2026, 9, 15, 8, 0),
            subjectName: 'Irodalom',
            subjectUid: 'uid-iro',
          ),
          _makeLesson(
            uid: 'w2-wed-mat',
            start: DateTime(2026, 9, 16, 8, 0),
            subjectName: 'Matematika',
            subjectUid: 'uid-mat',
          ),
          _makeLesson(
            uid: 'w2-thu-iro',
            start: DateTime(2026, 9, 17, 8, 0),
            subjectName: 'Irodalom',
            subjectUid: 'uid-iro',
          ),
          _makeLesson(
            uid: 'w2-fri-mat-held',
            start: DateTime(2026, 9, 18, 8, 0),
            subjectName: 'Matematika',
            subjectUid: 'uid-mat',
          ),
          _makeLesson(
            uid: 'w2-fri-mat-future',
            start: DateTime(2026, 9, 18, 14, 0),
            subjectName: 'Matematika',
            subjectUid: 'uid-mat',
            period: 6,
          ),
        ];

        // Reference time: Friday Sept 18 at 10:00 (so 14:00 lesson is in future).
        final coveredAll = <DateTime>{
          for (int d = 1; d <= 18; d++) DateTime(2026, 9, d),
        };
        final exactCounts = computeActualHeldLessonsBySubject(
          lessons: lessons,
          referenceDate: DateTime(2026, 9, 18, 10, 0),
          coveredSchoolDates: coveredAll,
        );
        // Held Matematika: Sept 2, 4, 7, 9, 14, 16, 18 (08:00) = 7 (Sept 11 cancelled, Sept 18 14:00 future).
        expect(exactCounts['uid:uid-mat'], 7);
        expect(exactCounts['uid:uid-dig'], 1);

        // Now project to Nov 20, 2026 (after Autumn Break Oct 23 – Nov 1):
        // Compare against a break-free schedule to prove Tanév rendje breaks &
        // national holidays are genuinely subtracted, and verify A/B alternating
        // week parity gives Digitális kultúra ~half of a 1x/week subject.
        final novCounts = computeActualHeldLessonsBySubject(
          lessons: lessons,
          referenceDate: DateTime(2026, 11, 20, 16, 0),
        );
        final noBreakSchedule = SchoolYearSchedule(
          schoolYearLabel: '2026/2027',
          sourceLabel: 'Test',
          fetchedAt: DateTime(2026, 9, 1),
          events: [
            SchoolYearEvent(
              id: 'test_first_day',
              title: 'Első tanítási nap',
              startDate: DateTime(2026, 9, 1),
              endDate: DateTime(2026, 9, 1),
              type: SchoolYearEventType.specialDay,
            ),
          ],
        );
        final novCountsNoBreaks = computeActualHeldLessonsBySubject(
          lessons: lessons,
          referenceDate: DateTime(2026, 11, 20, 16, 0),
          schoolYearSchedule: noBreakSchedule,
        );
        // Sept 1..Nov 20 has ~10.5 actual school weeks (autumn break skipped),
        // so Digitális kultúra (A-week Mondays only) should be ~5, strictly < 8!
        expect(novCounts['uid:uid-dig'], inInclusiveRange(4, 7));
        expect(novCounts['uid:uid-mat'], lessThan(novCountsNoBreaks['uid:uid-mat']!));
        expect(novCounts['uid:uid-mat'], greaterThanOrEqualTo(24));

        // Clamping test: totalHeldLessons is never less than missedHours.
        final clamped = groupOmissionsBySubject(
          [
            for (int i = 0; i < 4; i++)
              _makeOmission(
                uid: 'om-clamp-$i',
                subjectName: 'Digitális kultúra',
                subjectUid: 'uid-dig',
                date: DateTime(2026, 9, 7 + i, 9, 0),
              ),
          ],
          referenceLessons: lessons,
          referenceDate: DateTime(2026, 9, 18, 10, 0),
          coveredSchoolDates: coveredAll,
        );
        expect(clamped.first.missedHours, 4);
        expect(clamped.first.totalHeldLessons, greaterThanOrEqualTo(4));
      },
    );

    testWidgets(
      'Redesigned Absences subject card displays missed count on left and total held lessons on right without narrow-screen overflow',
      (tester) async {
        // Test narrow 360px phone viewport to guarantee zero RenderFlex overflow.
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final omissions = <Omission>[
          _makeOmission(
            uid: 'o1',
            subjectName: 'Magyar nyelv és irodalom',
            subjectUid: 'uid-magyar',
            date: DateTime(2026, 11, 10, 8, 0),
            state: OmissionState.excused,
          ),
          _makeOmission(
            uid: 'o2',
            subjectName: 'Magyar nyelv és irodalom',
            subjectUid: 'uid-magyar',
            date: DateTime(2026, 11, 12, 8, 0),
            state: OmissionState.pending,
          ),
          _makeOmission(
            uid: 'o3',
            subjectName: 'Magyar nyelv és irodalom',
            subjectUid: 'uid-magyar',
            date: DateTime(2026, 11, 17, 8, 0),
            state: OmissionState.unexcused,
          ),
        ];

        await tester.pumpWidget(
          _wrapWithProviders(
            prefs: const UserProfilePrefs(liquidGlassEnabled: true),
            home: Scaffold(
              body: MoreScreen(
                session: _testSession(),
                student: null,
                prefs: const UserProfilePrefs(liquidGlassEnabled: true),
                onPrefsChanged: (_) {},
                onLogout: () {},
                initialOmissions: omissions,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);

        final missedFinder = find.byKey(
          const ValueKey<String>('subject-missed-count-uid-magyar'),
        );
        final heldFinder = find.byKey(
          const ValueKey<String>('subject-held-total-uid-magyar'),
        );
        final pendingBadgeFinder = find.byKey(
          const ValueKey<String>('subject-pending-badge-uid-magyar'),
        );

        expect(missedFinder, findsOneWidget);
        expect(heldFinder, findsOneWidget);
        expect(pendingBadgeFinder, findsOneWidget);
        expect(find.textContaining('3 hiányzott óra'), findsOneWidget);
        expect(find.textContaining('Összesen:'), findsOneWidget);

        // Verify Left (missed count) vs Right (total held lessons) alignment.
        final missedRect = tester.getRect(missedFinder);
        final heldRect = tester.getRect(heldFinder);
        expect(missedRect.left, lessThan(heldRect.left));
      },
    );
  });

  group('5. Samsung One UI Now Bar Native Notification Compliance', () {
    test(
      'TintaLiveActivityManager.kt and AndroidManifest.xml satisfy Android 15/16 & Samsung One UI Now Bar requirements',
      () {
        final managerSrc = File(
          'android/app/src/main/kotlin/hu/mlnlbrt/tintanaplo/TintaLiveActivityManager.kt',
        ).readAsStringSync();
        final manifestSrc = File(
          'android/app/src/main/AndroidManifest.xml',
        ).readAsStringSync();

        // Manifest declares required promoted notification & standard notification permissions.
        expect(
          manifestSrc,
          contains('android.permission.POST_PROMOTED_NOTIFICATIONS'),
        );
        expect(manifestSrc, contains('android.permission.POST_NOTIFICATIONS'));

        // Strip comments so we strictly verify active Kotlin code.
        final codeLines = managerSrc
            .split('\n')
            .where((line) {
              final t = line.trim();
              return !t.startsWith('//') &&
                  !t.startsWith('*') &&
                  !t.startsWith('/*');
            })
            .join('\n');

        // Fresh v3 channel bumps past any stale IMPORTANCE_LOW / private-lockscreen channels.
        expect(codeLines, contains('CHANNEL_ID = "tinta_live_lesson_v3"'));
        expect(codeLines, contains('"tinta_live_lesson_v2"'));
        expect(codeLines, contains('NotificationManager.IMPORTANCE_DEFAULT'));
        expect(codeLines, isNot(contains('NotificationManager.IMPORTANCE_MIN')));
        expect(
          codeLines,
          isNot(
            contains('existing.importance >= NotificationManager.IMPORTANCE_LOW'),
          ),
        );
        expect(
          codeLines,
          contains('lockscreenVisibility = Notification.VISIBILITY_PUBLIC'),
        );

        // Required ongoing / anti-chronometer (no mm:ss timer) / promotion flags.
        expect(codeLines, contains('.setOngoing(true)'));
        expect(codeLines, contains('.setAutoCancel(false)'));
        expect(codeLines, contains('.setOnlyAlertOnce(true)'));
        expect(codeLines, contains('.setCategory(NotificationCompat.CATEGORY_PROGRESS)'));
        expect(codeLines, contains('.setVisibility(NotificationCompat.VISIBILITY_PUBLIC)'));
        expect(codeLines, contains('.setPriority(NotificationCompat.PRIORITY_DEFAULT)'));
        expect(codeLines, contains('.setWhen(0L)'));
        expect(codeLines, contains('.setShowWhen(false)'));
        expect(codeLines, contains('.setUsesChronometer(false)'));
        expect(codeLines, contains('.setChronometerCountDown(false)'));
        expect(codeLines, contains('.setRequestPromotedOngoing(true)'));
        expect(codeLines, contains('.setShortCriticalText(shortCriticalText)'));
        expect(codeLines, contains('NotificationCompat.ProgressStyle()'));
        expect(codeLines, contains('hasPromotableCharacteristics()'));

        // Must NOT set flags that break Now Bar / Android 16 promotion.
        expect(codeLines, isNot(contains('setColorized(true)')));
        expect(codeLines, isNot(contains('setGroupSummary(true)')));
        expect(codeLines, isNot(contains('setSilent(true)')));
      },
    );
  });

  group('6. Fun Fact Minimalist Popup, Igazolandó Denominator, Collapsed Past Events & Tall Sheet Slide-Down', () {
    testWidgets(
      'Fun fact tap and long press open minimalist popup with full text, Következő cycling, and Másolás clipboard copy',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        String? copiedClipboardText;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments as Map<dynamic, dynamic>;
            copiedClipboardText = args['text']?.toString();
          }
          return null;
        });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null);
        });

        const longFactA =
            'Ha 3 másodpercen belül felveszed a leejtett tollat, a tanár jogilag nem veheti észre, hogy közben félig alszol.';
        const longFactB =
            'Statisztikailag a kávé 90%-a csak azért létezik, hogy ne legyél bűnöző reggel 7-kor a nulladik óra előtt.';

        GreetingUtils.resetForTesting(funFacts: const [longFactA, longFactB]);

        final now = DateTime(2026, 11, 23, 10, 0);
        final session = _testSession();
        final cached = DashboardData(
          student: DemoDataService.instance.buildDemoStudent(),
          todaysLessons: const [],
          allGrades: const [],
          latestGrades: const [],
          homeworks: const [],
          tests: const [],
          activeSession: session,
        );
        final funPrefs = const UserProfilePrefs(liquidGlassEnabled: true)
            .withGreetingSubtitleMode(GreetingSubtitleMode.funFacts);

        await tester.pumpWidget(
          _wrapWithProviders(
            prefs: funPrefs,
            home: HomeScreen(
              initialSession: session,
              initialCachedData: cached,
              kretaClient: _StubHomeKretaClient(cached),
              prefs: funPrefs,
              onPrefsChanged: (_) {},
              onLogout: () {},
              clock: () => now,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        final tapTarget = find.byKey(
          const ValueKey<String>('home-fun-fact-tap-target'),
        );
        expect(tapTarget, findsOneWidget);
        final initialHomeFact = tester
            .widget<Text>(
              find.descendant(of: tapTarget, matching: find.byType(Text)),
            )
            .data!;

        // 1) Single tap opens minimalist popup showing the full untruncated text.
        await tester.tap(tapTarget);
        await tester.pumpAndSettle();
        final dialogFinder = find.byKey(
          const ValueKey<String>('home-fun-fact-dialog'),
        );
        expect(dialogFinder, findsOneWidget);
        expect(
          find.descendant(
            of: dialogFinder,
            matching: find.text(initialHomeFact),
          ),
          findsOneWidget,
        );

        // 2) Tapping Következő cycles fact inside popup AND updates Home screen.
        await tester.tap(
          find.byKey(const ValueKey<String>('home-fun-fact-next-btn')),
        );
        await tester.pumpAndSettle();
        final expectedSecond =
            initialHomeFact == longFactA ? longFactB : longFactA;
        expect(
          find.descendant(
            of: dialogFinder,
            matching: find.text(expectedSecond),
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<Text>(
                find.descendant(of: tapTarget, matching: find.byType(Text)),
              )
              .data,
          expectedSecond,
        );

        // 3) Tapping Másolás copies full text to clipboard and displays confirmation.
        await tester.tap(
          find.byKey(const ValueKey<String>('home-fun-fact-copy-btn')),
        );
        await tester.pump();
        expect(copiedClipboardText, expectedSecond);
        expect(find.text('Másolva!'), findsOneWidget);

        // Close dialog (cancels reset timer cleanly on dispose).
        await tester.tap(
          find.byKey(const ValueKey<String>('home-fun-fact-close-btn')),
        );
        await tester.pumpAndSettle();
        expect(dialogFinder, findsNothing);

        // 4) Long press also opens the minimalist popup cleanly.
        await tester.longPress(tapTarget);
        await tester.pumpAndSettle();
        expect(dialogFinder, findsOneWidget);
      },
    );

    test(
      'Igazolandó (pending) absences NEVER reduce totalHeldLessons (7 lessons/wk * 11 weeks = 77, not 74)',
      () {
        // Build 11 exact non-holiday school weeks (Sept 7 .. Nov 27, 2026 skipping
        // national Autumn Break Oct 23 .. Nov 1) with 7 lessons/week of Matematika:
        // Mon(2), Tue(1), Wed(2), Thu(1), Fri(1) = 7 lessons/wk.
        final schedule = SchoolYearSchedule(
          schoolYearLabel: '2026/2027',
          sourceLabel: 'Test',
          fetchedAt: DateTime(2026, 9, 1),
          events: [
            SchoolYearEvent(
              id: 'test_first_day',
              title: 'Első tanítási nap',
              startDate: DateTime(2026, 9, 7),
              endDate: DateTime(2026, 9, 7),
              type: SchoolYearEventType.specialDay,
            ),
            SchoolYearEvent(
              id: 'test_autumn',
              title: 'Őszi szünet',
              startDate: DateTime(2026, 10, 26),
              endDate: DateTime(2026, 10, 30),
              type: SchoolYearEventType.schoolBreak,
            ),
          ],
        );

        // 12 calendar weeks from Mon Sept 7 .. Fri Nov 27 minus 1 autumn break week = 11 school weeks = 77 lessons!
        final lessons = <Lesson>[];
        final coveredDates = <DateTime>{};
        var cursor = DateTime(2026, 9, 7);
        final end = DateTime(2026, 11, 27);
        var uidCounter = 0;
        while (!cursor.isAfter(end)) {
          coveredDates.add(cursor);
          final isBreak =
              !cursor.isBefore(DateTime(2026, 10, 26)) &&
              !cursor.isAfter(DateTime(2026, 10, 30));
          if (!isBreak && cursor.weekday >= 1 && cursor.weekday <= 5) {
            final countForDay =
                (cursor.weekday == 1 || cursor.weekday == 3) ? 2 : 1;
            for (int p = 1; p <= countForDay; p++) {
              uidCounter++;
              lessons.add(
                _makeLesson(
                  uid: 'mat-$uidCounter',
                  start: DateTime(
                    cursor.year,
                    cursor.month,
                    cursor.day,
                    7 + p,
                    0,
                  ),
                  subjectName: 'Matematika',
                  subjectUid: 'uid-mat-7',
                  period: p,
                ),
              );
            }
          }
          cursor = DateTime(cursor.year, cursor.month, cursor.day + 1);
        }
        expect(lessons.length, 77);

        // 3 igazolandó (pending) absences + 2 igazolt + 1 igazolatlan on those held periods
        final omissions = <Omission>[
          _makeOmission(
            uid: 'p1',
            subjectName: 'Matematika',
            subjectUid: 'uid-mat-7',
            date: DateTime(2026, 11, 23, 8, 0),
            classNo: 1,
            state: OmissionState.pending,
          ),
          _makeOmission(
            uid: 'p2',
            subjectName: 'Matematika',
            subjectUid: 'uid-mat-7',
            date: DateTime(2026, 11, 23, 9, 0),
            classNo: 2,
            state: OmissionState.pending,
          ),
          _makeOmission(
            uid: 'p3',
            subjectName: 'Matematika',
            subjectUid: 'uid-mat-7',
            date: DateTime(2026, 11, 24, 8, 0),
            classNo: 1,
            state: OmissionState.pending,
          ),
          _makeOmission(
            uid: 'e1',
            subjectName: 'Matematika',
            subjectUid: 'uid-mat-7',
            date: DateTime(2026, 9, 14, 8, 0),
            classNo: 1,
            state: OmissionState.excused,
          ),
          _makeOmission(
            uid: 'u1',
            subjectName: 'Matematika',
            subjectUid: 'uid-mat-7',
            date: DateTime(2026, 10, 5, 8, 0),
            classNo: 1,
            state: OmissionState.unexcused,
          ),
        ];

        final groups = groupOmissionsBySubject(
          omissions,
          referenceLessons: lessons,
          referenceDate: DateTime(2026, 11, 27, 16, 0),
          schoolYearSchedule: schedule,
          coveredSchoolDates: coveredDates,
        );
        expect(groups.length, 1);
        expect(groups.first.pendingHours, 3);
        expect(groups.first.missedHours, 5);
        expect(groups.first.totalHeldLessons, 77);

        // Even if /OrarendElemek omitted the 3 periods where igazolandó omissions occurred,
        // period-slot reconciliation still preserves the exact 77 total held lessons!
        final lessonsMissingPending3 = lessons
            .where(
              (l) =>
                  !(l.start.year == 2026 &&
                      l.start.month == 11 &&
                      l.start.day == 23) &&
                  !(l.start.year == 2026 &&
                      l.start.month == 11 &&
                      l.start.day == 24),
            )
            .toList();
        expect(lessonsMissingPending3.length, 74);

        final reconciled = groupOmissionsBySubject(
          omissions,
          referenceLessons: lessonsMissingPending3,
          referenceDate: DateTime(2026, 11, 27, 16, 0),
          schoolYearSchedule: schedule,
          coveredSchoolDates: coveredDates,
        );
        expect(reconciled.first.totalHeldLessons, 77);

        // Also verify Lesson.fromJson never drops lessons when KRÉTA sends null booleans/dates.
        final parsedNullFlags = Lesson.fromJson({
          'Uid': 'null-flag-1',
          'Datum': '2026-11-23T00:00:00Z',
          'Oraszam': 1,
          'KezdetIdopont': '2026-11-23T08:00:00Z',
          'VegIdopont': '2026-11-23T08:45:00Z',
          'Nev': 'Matematika',
          'Tantargy': {
            'Uid': 'uid-mat-7',
            'Nev': 'Matematika',
            'Kategoria': {'Uid': 'k', 'Nev': 'Altalanos', 'Leiras': 'Általános'},
          },
          'Allapot': {'Uid': 'm', 'Nev': 'Megtartott', 'Leiras': 'Megtartott'},
          'IsTanuloHaziFeladatEnabled': null,
          'IsHaziFeladatMegoldva': null,
          'IsDigitalisOra': null,
          'Letrehozas': null,
          'UtolsoModositas': null,
        });
        expect(parsedNullFlags.uid, 'null-flag-1');
        expect(parsedNullFlags.canStudentEditHomework, isFalse);
      },
    );

    testWidgets(
      'Tanév rendje collapses past events by default under Elmúlt események (N) and toggles smoothly on tap',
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
            prefs: const UserProfilePrefs(liquidGlassEnabled: true),
            home: SchoolYearScheduleScreen(
              student: null,
              instituteCode: 'klik-collapsed-past',
              prefs: const UserProfilePrefs(liquidGlassEnabled: true),
              scheduleService: service,
              clock: () => DateTime(2026, 11, 20),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final toggleFinder = find.byKey(
          const ValueKey<String>('school-year-past-events-toggle'),
        );
        expect(toggleFinder, findsOneWidget);
        expect(find.textContaining('Elmúlt események ('), findsOneWidget);
        // Upcoming winter break is immediately visible without scrolling past old dates!
        expect(find.text('Téli szünet'), findsWidgets);

        // Past events start collapsed (AnimatedCrossFade at showFirst).
        final crossFadeBefore = tester.widget<AnimatedCrossFade>(
          find.byType(AnimatedCrossFade).first,
        );
        expect(crossFadeBefore.crossFadeState, CrossFadeState.showFirst);

        // Tap toggle -> expands smoothly to reveal past milestones.
        await tester.tap(toggleFinder);
        await tester.pumpAndSettle();
        final crossFadeAfter = tester.widget<AnimatedCrossFade>(
          find.byType(AnimatedCrossFade).first,
        );
        expect(crossFadeAfter.crossFadeState, CrossFadeState.showSecond);
        expect(find.text('Elmúlt'), findsWidgets);
      },
    );

    testWidgets(
      'Tall FloatingGlassSheet glides smoothly off bottom viewport via SlideTransition on high-velocity downward fling',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          _wrapWithProviders(
            prefs: const UserProfilePrefs(liquidGlassEnabled: true),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () {
                      showFloatingGlassSheet<void>(
                        context: context,
                        builder: (sheetCtx) => Align(
                          alignment: Alignment.bottomCenter,
                          heightFactor: 1.0,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: 560,
                              maxHeight:
                                  MediaQuery.sizeOf(sheetCtx).height * 0.84,
                            ),
                            child: FrostedBottomSheetSurface(
                              key: const ValueKey<String>('tall-sheet-surface'),
                              prefs: const UserProfilePrefs(
                                liquidGlassEnabled: true,
                              ),
                              child: SizedBox(
                                height: 680,
                                child: Column(
                                  children: [
                                    const Padding(
                                      padding: EdgeInsets.all(16),
                                      child: Text('TallAbsencesHeader'),
                                    ),
                                    Expanded(
                                      child: ListView.builder(
                                        itemCount: 20,
                                        itemBuilder: (_, i) => ListTile(
                                          title: Text('Hiányzás #$i'),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                    child: const Text('OpenTallSheet'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('OpenTallSheet'));
        await tester.pumpAndSettle();

        final surfaceFinder = find.byKey(
          const ValueKey<String>('tall-sheet-surface'),
        );
        expect(surfaceFinder, findsOneWidget);
        expect(find.byType(SlideTransition), findsWidgets);
        final restTop = tester.getTopLeft(surfaceFinder).dy;

        // Perform a fast downward fling on the tall sheet header.
        await tester.fling(
          find.text('TallAbsencesHeader'),
          const Offset(0, 110),
          1800.0,
        );
        // Start reverse ticker (t = 0) and advance 70ms into the 280ms velocity-
        // driven SlideTransition: sheet must carry downward momentum smoothly
        // well past the legacy 28px cliff and continue monotonically downward.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 70));
        expect(surfaceFinder, findsOneWidget);
        final midTop = tester.getTopLeft(surfaceFinder).dy;
        expect(midTop, greaterThan(restTop + 250.0));

        await tester.pump(const Duration(milliseconds: 90));
        expect(surfaceFinder, findsOneWidget);
        final laterTop = tester.getTopLeft(surfaceFinder).dy;
        expect(laterTop, greaterThan(midTop));

        // After full transition completes, sheet is cleanly dismissed off-screen.
        await tester.pumpAndSettle();
        expect(surfaceFinder, findsNothing);
      },
    );
  });
}
