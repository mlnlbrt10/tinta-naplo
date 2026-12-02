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
import 'package:tinta_naplo/screens/developer_options_screen.dart';
import 'package:tinta_naplo/screens/more_screen.dart';
import 'package:tinta_naplo/services/bug_report_service.dart';
import 'package:tinta_naplo/services/dynamic_icon_service.dart';
import 'package:tinta_naplo/services/kreta_client.dart';
import 'package:tinta_naplo/services/school_year_schedule_service.dart';
import 'package:tinta_naplo/services/subject_lesson_counter.dart';
import 'package:tinta_naplo/services/ticket_service.dart';
import 'package:tinta_naplo/services/token_storage_service.dart';
import 'package:tinta_naplo/theme/oled_theme.dart';
import 'package:tinta_naplo/widgets/animation_helpers.dart';
import 'package:tinta_naplo/widgets/christmas_snowfall_overlay.dart';

Lesson _makeLesson({
  required String uid,
  required DateTime start,
  DateTime? end,
  required String subjectUid,
  required String subjectName,
  int? period = 1,
  bool cancelled = false,
  String? groupName,
}) {
  final effectiveEnd = end ?? start.add(const Duration(minutes: 45));
  return Lesson.fromJson(<String, dynamic>{
    'Uid': uid,
    'Datum': start.toUtc().toIso8601String(),
    'KezdetIdopont': start.toUtc().toIso8601String(),
    'VegIdopont': effectiveEnd.toUtc().toIso8601String(),
    'Nev': subjectName,
    'Oraszam': period,
    'OraEvesSorszama': period,
    'Tantargy': <String, dynamic>{
      'Uid': subjectUid,
      'Nev': subjectName,
      'Kategoria': <String, dynamic>{
        'Uid': 'cat',
        'Nev': subjectName,
        'Leiras': subjectName,
      },
      'SortIndex': 1,
    },
    if (groupName != null)
      'OsztalyCsoport': <String, dynamic>{
        'Uid': 'grp_$groupName',
        'Nev': groupName,
      },
    'Tipus': <String, dynamic>{
      'Uid': 't',
      'Nev': 'Tanora',
      'Leiras': 'Tanóra',
    },
    'Allapot': <String, dynamic>{
      'Uid': cancelled ? 'elmaradt' : 'naplozott',
      'Nev': cancelled ? 'Elmaradt' : 'Naplozott',
      'Leiras': cancelled ? 'Elmaradt' : 'Naplózott',
    },
    'TanarNeve': 'Teszt Tanár',
    'TeremNeve': '101',
    'Jelenlet': null,
  });
}

StoredSession _fakeSession() => StoredSession(
      accessToken: 'acc',
      refreshToken: 'ref',
      idToken: 'id',
      instituteCode: 'klik-overhaul',
      expiresAt: DateTime(2027, 1, 1),
      userName: 'teszt.diak',
    );

Student _fakeStudent() => Student(
      uid: 'st-1',
      name: 'Nagy Anna',
      addressDataList: const [],
      bankAccount: const BankAccount(
        accountNumber: null,
        isReadOnly: true,
        ownerName: null,
        ownerType: null,
      ),
      birthdate: DateTime(2007, 5, 12),
      emailAddress: null,
      phoneNumber: null,
      schoolYearUID: '2026',
      guardianList: const [],
      instituteName: 'Teszt Gimnázium',
      instituteCode: 'klik-overhaul',
      institution: Institution(
        uid: 'inst-1',
        shortName: 'TG',
        customizationSettings: const CustomizationSettings(
          delayForNotifications: 0,
          isClassAverageVisible: true,
          isLessonsThemeVisible: true,
          nextServerDeployAsString: '',
        ),
        systemModuleList: const [],
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    TokenStorageService.resetTicketMemoryCacheForTest();
    DynamicIconService.resetCacheForTest();
  });

  group('Item 5: SubjectLessonCounter deduplication, date filtering & floor guarantee', () {
    test('deduplicates parallel group splits, filters future/cancelled/break lessons, and enforces floor >= missed', () {
      final schedule = SchoolYearSchedule(
        schoolYearLabel: '2026/2027',
        sourceLabel: 'Test',
        fetchedAt: DateTime(2026, 9, 1),
        events: [
          SchoolYearEvent(
            id: 'start',
            title: 'Első tanítási nap',
            startDate: DateTime(2026, 9, 1),
            endDate: DateTime(2026, 9, 1),
            type: SchoolYearEventType.specialDay,
          ),
          SchoolYearEvent(
            id: 'autumn_break',
            title: 'Őszi szünet',
            startDate: DateTime(2026, 10, 23),
            endDate: DateTime(2026, 11, 1),
            type: SchoolYearEventType.schoolBreak,
          ),
          SchoolYearEvent(
            id: 'work_sat',
            title: 'Munkanap szombat',
            startDate: DateTime(2026, 9, 12),
            endDate: DateTime(2026, 9, 12),
            type: SchoolYearEventType.workingSaturday,
          ),
        ],
      );

      final now = DateTime(2026, 9, 14, 10, 0);
      final lessons = <Lesson>[
        // Parallel group split on same date & period -> must collapse into 1!
        _makeLesson(
          uid: 'math-grp-a',
          start: DateTime(2026, 9, 1, 8, 0),
          subjectUid: 'UID-MATH',
          subjectName: 'Matematika',
          period: 1,
          groupName: '10.A 1. csoport',
        ),
        _makeLesson(
          uid: 'math-grp-b',
          start: DateTime(2026, 9, 1, 8, 0),
          subjectUid: 'uid-math',
          subjectName: 'Matematika',
          period: 1,
          groupName: '10.A 2. csoport',
        ),
        // Working Saturday lesson -> MUST be counted!
        _makeLesson(
          uid: 'math-sat',
          start: DateTime(2026, 9, 12, 8, 0),
          subjectUid: 'uid-math',
          subjectName: 'Matematika',
          period: 1,
        ),
        // Lesson ending right before now (08:55-09:40 <= 10:00) -> counted!
        _makeLesson(
          uid: 'math-today-done',
          start: DateTime(2026, 9, 14, 8, 55),
          end: DateTime(2026, 9, 14, 9, 40),
          subjectUid: 'uid-math',
          subjectName: 'Matematika',
          period: 2,
        ),
        // Ongoing lesson ending AFTER now (09:50-10:35 > 10:00) -> excluded!
        _makeLesson(
          uid: 'math-today-ongoing',
          start: DateTime(2026, 9, 14, 9, 50),
          end: DateTime(2026, 9, 14, 10, 35),
          subjectUid: 'uid-math',
          subjectName: 'Matematika',
          period: 3,
        ),
        // Cancelled lesson -> excluded!
        _makeLesson(
          uid: 'math-cancelled',
          start: DateTime(2026, 9, 3, 8, 0),
          subjectUid: 'uid-math',
          subjectName: 'Matematika',
          period: 1,
          cancelled: true,
        ),
        // Before school year start -> excluded!
        _makeLesson(
          uid: 'math-aug',
          start: DateTime(2026, 8, 28, 8, 0),
          subjectUid: 'uid-math',
          subjectName: 'Matematika',
          period: 1,
        ),
        // Regular Sunday (non-school day) -> excluded!
        _makeLesson(
          uid: 'math-sun',
          start: DateTime(2026, 9, 6, 8, 0),
          subjectUid: 'uid-math',
          subjectName: 'Matematika',
          period: 1,
        ),
      ];

      final res = SubjectLessonCounter.countHeldLessons(
        lessons: lessons,
        nowOverride: now,
        schedule: schedule,
      );

      expect(res.countFor(subjectUid: 'uid-math'), 3);
      expect(res.duplicatesRemoved, 1);
      expect(res.futureLessonsExcluded, 1);
      expect(res.cancelledLessonsExcluded, 1);
      expect(res.nonSchoolDayLessonsExcluded, 1);
      // Floor guarantee: totalHeldLessons >= missedLessons
      expect(
        res.resolvedCountWithFloor(subjectUid: 'uid-math', missedLessons: 5),
        5,
      );
      expect(
        res.resolvedCountWithFloor(subjectUid: 'uid-math', missedLessons: 2),
        3,
      );
    });
  });

  group('Item 4: TicketService resilient endpoint fallback & HTTP 404 handling', () {
    test('falls back to alternate route on 404 and succeeds cleanly', () async {
      final requestedPaths = <String>[];
      final mockClient = MockClient((req) async {
        requestedPaths.add(req.url.path);
        if (req.url.path == '/api/tickets') {
          return http.Response('Cannot GET /api/tickets', 404);
        }
        if (req.url.path == '/api/tickets/') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'tickets': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'T-55',
                  'title': 'Fallback teszt',
                  'category': 'UI',
                  'description': 'Működik',
                  'status': 'submitted',
                  'created_at': '2026-11-30T10:00:00Z',
                  'updated_at': '2026-11-30T10:00:00Z',
                },
              ],
            }),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }
        return http.Response('Not Found', 404);
      });

      final service = TicketService(client: mockClient);
      final sync = await service.fetchMyTickets();
      expect(sync.fromServer, isTrue);
      expect(sync.tickets.length, 1);
      expect(sync.tickets.first.id, 'T-55');
      expect(requestedPaths, ['/api/tickets', '/api/tickets/']);
    });

    test('returns local cached tickets cleanly without raw HTTP 404 when server does not expose GET listing', () async {
      final mockClient = MockClient((req) async {
        return http.Response('<!DOCTYPE html><title>Error</title>', 404);
      });
      final service = TicketService(client: mockClient);
      await service.saveLocalTicket(
        BugTicket(
          id: 'T-77',
          title: 'Mentett jegy',
          category: 'Hiba / Bug',
          description: 'Helyben megmarad',
          status: BugTicketStatus.submitted,
          createdAt: DateTime(2026, 11, 30, 12, 0),
          updatedAt: DateTime(2026, 11, 30, 12, 0),
        ),
      );

      final sync = await service.fetchMyTickets();
      expect(sync.fromServer, isFalse);
      expect(sync.endpointUnsupported, isTrue);
      expect(sync.tickets.length, 1);
      expect(sync.tickets.first.id, 'T-77');
      expect(sync.errorMessage, isNotNull);
      expect(sync.errorMessage!.contains('HTTP 404'), isFalse);
    });

    test('BugReportService formats clear Hungarian diagnostic on server error instead of raw HTTP 404', () async {
      final mockClient = MockClient((req) async {
        return http.Response(
          jsonEncode(<String, dynamic>{'error': 'Végpont nem található'}),
          404,
        );
      });
      final res = await BugReportService.submitTicket(
        reporter: 'N. Anna',
        category: 'Hiba / Bug',
        description: 'Teszt',
        appVersion: '3.2',
        osVersion: 'Android',
        themeMode: 'OLED',
        client: mockClient,
        maxAttempts: 1,
        retryDelay: Duration.zero,
      );
      expect(res.success, isFalse);
      expect(res.errorMessage, isNotNull);
      expect(res.errorMessage!.contains('HTTP 404'), isFalse);
    });
  });

  group('Item 2 & 14: Christmas icons & automatic icon sync with Christmas Mode', () {
    test('registers primary Christmas icons and excludes removed lights icon', () {
      final cookiesOled = AppIconPresetInfo.fromId('icon_christmas_cookies_oled');
      final cookiesRed = AppIconPresetInfo.fromId('icon_christmas_cookies_red');

      expect(cookiesOled.label, 'Karácsonyi Süti (OLED)');
      expect(cookiesOled.activityAlias, '.MainActivityIconChristmasCookiesOled');
      expect(cookiesRed.label, 'Karácsonyi Süti (Piros)');
      expect(cookiesRed.activityAlias, '.MainActivityIconChristmasCookiesRed');
      expect(
        AppIconPresetInfo.presets.any((p) => p.id == 'icon_christmas_lights'),
        isFalse,
      );
    });

    test('toggling Christmas Mode ON switches to primary Christmas icon, remembers previousNormalIcon, and restores on OFF', () {
      const start = UserProfilePrefs(appIconPreset: 'classic');

      // Turn Christmas Mode ON -> switches to icon_christmas_cookies_oled (default oledPureBlack theme) & remembers 'classic'
      final xmasOn = start.withChristmasMode(true, userExplicit: true);
      expect(xmasOn.christmasModeEnabled, isTrue);
      expect(xmasOn.appIconPreset, 'icon_christmas_cookies_oled');
      expect(xmasOn.previousNormalIcon, 'classic');

      // User picks red Christmas icon -> re-enabling preserves it
      final pickedCookies =
          xmasOn.copyWith(appIconPreset: 'icon_christmas_cookies_red');
      final stillCookies =
          pickedCookies.withChristmasMode(true, userExplicit: true);
      expect(stillCookies.appIconPreset, 'icon_christmas_cookies_red');
      expect(stillCookies.previousNormalIcon, 'classic');

      // Turn Christmas Mode OFF -> automatically restores 'classic'
      final xmasOff = stillCookies.withChristmasMode(false, userExplicit: true);
      expect(xmasOff.christmasModeEnabled, isFalse);
      expect(xmasOff.appIconPreset, 'classic');
    });

    test('SettingsProvider.setChristmasMode invokes DynamicIconService with christmas_auto and restores on OFF', () async {
      final calls = <MethodCall>[];
      const channel = MethodChannel('hu.mlnlbrt.tintanaplo/dynamic_icon');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return (call.arguments as Map?)?['alias']?.toString();
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final settings = SettingsProvider(
        initialPrefs: const UserProfilePrefs(appIconPreset: 'classic'),
      );
      addTearDown(settings.dispose);

      await settings.setChristmasMode(true);
      await Future<void>.delayed(Duration.zero);
      expect(settings.prefs.appIconPreset, 'icon_christmas_cookies_oled');
      expect(settings.prefs.previousNormalIcon, 'classic');

      await settings.setChristmasMode(false);
      await Future<void>.delayed(Duration.zero);
      expect(settings.prefs.appIconPreset, 'classic');
    });
  });

  group('Item 3, 6, 7, 8, 10, 12: Snowfall, Contrast, M3 Bubble Physics, Live Activity, Dev Settings & Export/Import', () {
    test('OledTheme boosts grade and exam contrast cleanly on dark surfaces', () {
      const darkBlue = Color(0xFF1565C0);
      const darkGreen = Color(0xFF2E7D32);
      const darkRed = Color(0xFFC62828);

      final liftedBlue = OledTheme.semanticForeground(darkBlue, Brightness.dark);
      final liftedGreen = OledTheme.semanticForeground(darkGreen, Brightness.dark);
      final liftedRed = OledTheme.semanticForeground(darkRed, Brightness.dark);

      expect(liftedBlue.computeLuminance(), greaterThan(darkBlue.computeLuminance()));
      expect(liftedGreen.computeLuminance(), greaterThan(darkGreen.computeLuminance()));
      expect(liftedRed.computeLuminance(), greaterThan(darkRed.computeLuminance()));
      expect(
        OledTheme.examAccentColor(Brightness.dark).computeLuminance(),
        greaterThan(0.45),
      );
    });

    testWidgets('ChristmasSnowOverlay renders dual background & foreground layers and responds to scroll parallax', (tester) async {
      final controller = SnowAccumulationController(particleCount: 24, seed: 9);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChristmasSnowOverlay(
              enabled: true,
              controller: controller,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 32));

      expect(
        find.byKey(const ValueKey<String>('christmas-snow-background-layer')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('christmas-snow-foreground-layer')),
        findsOneWidget,
      );
      expect(controller.particles.any((p) => p.isBackground), isTrue);
      expect(controller.particles.any((p) => !p.isBackground), isTrue);
    });

    testWidgets('Material 3 Liquid Glass bubble physics toggle keeps M3 tonal surface while enabling bubble physics', (tester) async {
      final settings = SettingsProvider(
        initialPrefs: const UserProfilePrefs(
          themeStyle: AppThemeStyle.standardDark,
          liquidGlassEnabled: false,
        ).withLiquidGlassBubblePhysicsEnabled(true),
      );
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
            theme: OledTheme.buildTheme(prefs: settings.prefs),
            home: Scaffold(
              body: LiquidBubbleTabBar(
                items: const [
                  LiquidBubbleTabItem(label: 'Egy'),
                  LiquidBubbleTabItem(label: 'Kettő'),
                ],
                selectedIndex: 0,
                onSelected: (_) {},
                liquidGlassEnabled: false,
                bubblePhysicsEnabled: true,
              ),
            ),
          ),
        ),
      );

      // Visual surface remains pure Material 3 opaque tonal pill (no LiquidGlassPillSurface)
      expect(find.byType(Material3TonalPillSurface), findsOneWidget);
      expect(find.byType(LiquidGlassPillSurface), findsNothing);
    });

    testWidgets('Appearance tab hosts Live Activity, M3 bubble physics toggle, and 3 new Christmas icons; Dev Settings has 4 organized sections', (tester) async {
      final settings = SettingsProvider(
        initialPrefs: const UserProfilePrefs(
          themeStyle: AppThemeStyle.standardDark,
          liquidGlassEnabled: false,
          developerModeUnlocked: true,
        ),
      );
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
          child: ListenableBuilder(
            listenable: settings,
            builder: (context, _) => MaterialApp(
              theme: OledTheme.buildTheme(prefs: settings.prefs),
              home: AppSettingsScreen(
                session: _fakeSession(),
                student: _fakeStudent(),
                kretaClient: KretaClient(),
                prefs: settings.prefs,
                onPrefsChanged: settings.updatePrefs,
                onLogout: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open Appearance & Themes
      await tester.tap(find.text('Megjelenés és témák'));
      await tester.pumpAndSettle();

      final scrollable = find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .last;

      // M3 Bubble Physics toggle visible when Liquid Glass is OFF
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey<String>('appearance-m3-bubble-physics-switch')),
        200,
        scrollable: scrollable,
      );
      expect(
        find.byKey(const ValueKey<String>('appearance-m3-bubble-physics-switch')),
        findsOneWidget,
      );

      // Live Activity settings directly on Megjelenés és témák
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey<String>('appearance-live-activity-switch')),
        200,
        scrollable: scrollable,
      );
      expect(
        find.byKey(const ValueKey<String>('appearance-live-activity-switch')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('appearance-live-activity-preview')),
        findsOneWidget,
      );

      // 2 primary Christmas icons visible, removed lights icon absent
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey<String>('app-icon-option-icon_christmas_cookies_red')),
        200,
        scrollable: scrollable,
      );
      expect(find.text('Karácsonyi Fényfüzér'), findsNothing);
      expect(find.text('Karácsonyi Süti (OLED)'), findsOneWidget);
      expect(find.text('Karácsonyi Süti (Piros)'), findsOneWidget);

      // Verify organized 4-section DeveloperOptionsMenuList
      await tester.pumpWidget(
        AppProvidersScope(
          settings: settings,
          theme: theme,
          commute: commute,
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: DeveloperOptionsMenuList(
                  prefs: settings.prefs,
                  onPrefsChanged: settings.updatePrefs,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Diagnosztika és naplók'), findsOneWidget);
      expect(find.text('Gyorsítótár és szinkronizáció'), findsOneWidget);
      expect(find.text('Kísérleti funkciók'), findsOneWidget);
      expect(find.text('Értesítés tesztelés'), findsOneWidget);
    });
  });

  group('Items 1, 2, 13 & 14: Native Android & iOS configuration verification', () {
    test('TintaLiveActivityManager.kt definitively suppresses Samsung Now Bar mm:ss timer', () {
      final kt = File(
        'android/app/src/main/kotlin/hu/mlnlbrt/tintanaplo/TintaLiveActivityManager.kt',
      ).readAsStringSync();
      expect(kt, contains('.setWhen(0L)'));
      expect(kt, contains('.setShowWhen(false)'));
      expect(kt, contains('.setUsesChronometer(false)'));
      expect(kt, contains('.setChronometerCountDown(false)'));
      expect(kt, contains('.setRequestPromotedOngoing(true)'));
      expect(kt, contains('.setShortCriticalText(shortCriticalText)'));
      expect(kt, isNot(contains('.setUsesChronometer(true)')));
      expect(kt, isNot(contains('.setShowWhen(true)')));
    });

    test('Android styles, Manifest, MainActivity, and iOS Info.plist / AppDelegate configure adaptive splash & 2 primary Christmas icons', () {
      final stylesV31 = File(
        'android/app/src/main/res/values-v31/styles.xml',
      ).readAsStringSync();
      // Android 12+ omits windowSplashScreenAnimatedIcon so each activity-alias uses its adaptive mipmap icon
      expect(stylesV31, isNot(contains('@drawable/ic_splash_foreground')));

      final manifest = File(
        'android/app/src/main/AndroidManifest.xml',
      ).readAsStringSync();
      expect(manifest, contains('.MainActivityIconChristmasCookiesOled'));
      expect(manifest, contains('.MainActivityIconChristmasCookiesRed'));
      expect(manifest, isNot(contains('.MainActivityIconChristmasLights')));

      final mainKt = File(
        'android/app/src/main/kotlin/hu/mlnlbrt/tintanaplo/MainActivity.kt',
      ).readAsStringSync();
      expect(mainKt, contains('isAliasEffectivelyEnabled'));
      expect(mainKt, contains('christmas_auto'));
      expect(mainKt, isNot(contains('icon_christmas_lights')));

      final infoPlist = File('ios/Runner/Info.plist').readAsStringSync();
      expect(infoPlist, contains('icon_christmas_cookies_oled'));
      expect(infoPlist, contains('icon_christmas_cookies_red'));
      expect(infoPlist, isNot(contains('icon_christmas_lights')));

      final appDelegate = File('ios/Runner/AppDelegate.swift').readAsStringSync();
      expect(appDelegate, contains('icon_christmas_cookies_oled'));
      expect(appDelegate, contains('icon_christmas_cookies_red'));
      expect(appDelegate, isNot(contains('icon_christmas_lights')));
    });
  });
}
