import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:tinta_naplo/providers/app_providers.dart';
import 'package:tinta_naplo/screens/home_screen.dart';
import 'package:tinta_naplo/screens/more_screen.dart';
import 'package:tinta_naplo/services/bug_report_service.dart';
import 'package:tinta_naplo/services/commute_plan_service.dart';
import 'package:tinta_naplo/services/kreta_client.dart';
import 'package:tinta_naplo/services/menetrend_service.dart';
import 'package:tinta_naplo/services/ticket_service.dart';
import 'package:tinta_naplo/services/token_storage_service.dart';
import 'package:tinta_naplo/theme/oled_theme.dart';
import 'package:tinta_naplo/widgets/animation_helpers.dart';
import 'package:tinta_naplo/widgets/bug_report_sheet.dart';
import 'package:tinta_naplo/widgets/commute_plan_widgets.dart';
import 'package:tinta_naplo/widgets/frosted_inspection_modal.dart';

StoredSession _testSession() => StoredSession(
      accessToken: 'tok',
      refreshToken: 'ref',
      idToken: 'id',
      instituteCode: 'inst',
      userName: 'student1',
      expiresAt: DateTime.now().add(const Duration(hours: 1)),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    UserProfilePrefs.syncActiveGlobals(const UserProfilePrefs());
  });

  group('Workstream 1: MenetrendGO stop/route autocomplete & offline fallback', () {
    test('MenetrendService.searchRoutes queries GraphQL and sanitizes results',
        () async {
      final requestedBodies = <String>[];
      final mockClient = MockClient((req) async {
        requestedBodies.add(req.body);
        return http.Response(
          jsonEncode(<String, dynamic>{
            'data': <String, dynamic>{
              'routes': <Map<String, dynamic>>[
                <String, dynamic>{
                  'gtfsId': 'r1',
                  'shortName': 'S30',
                  'longName': 'Budapest-Nyugati - Vác - Szob',
                  'mode': 'RAIL',
                },
                <String, dynamic>{
                  'gtfsId': 'r2',
                  'shortName': '8020',
                  'longName': 'Eger - Hatvan - Budapest',
                  'mode': 'BUS',
                },
              ],
            },
          }),
          200,
        );
      });

      final service = MenetrendService(httpClient: mockClient);
      final routes = await service.searchRoutes('S30');

      expect(requestedBodies, hasLength(1));
      expect(requestedBodies.first, contains('routes(name:'));
      expect(routes, hasLength(2));
      expect(routes.first.shortName, 'S30');
      expect(routes.first.mode, MenetrendTransportMode.rail);
      expect(routes[1].shortName, '8020');
      expect(routes[1].mode, MenetrendTransportMode.coach);

      final offlineService = MenetrendService(
        httpClient: MockClient((_) async => throw const SocketException('offline')),
      );
      expect(await offlineService.searchRoutes('S30'), isEmpty);
    });

    testWidgets('Utazási terv editor renders Menetrend stop field & B-plan flow',
        (tester) async {
      const prefs = UserProfilePrefs();
      await tester.pumpWidget(
        MaterialApp(
          theme: OledTheme.buildTheme(prefs: prefs),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () {
                  showCommutePlanEditorModal(
                    ctx,
                    accountKey: 'inst::student1',
                    initialDate: DateTime(2026, 12, 14),
                    prefs: prefs,
                  );
                },
                child: const Text('OpenCommuteEditor'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('OpenCommuteEditor'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('commute-default-stop-field')),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('commute-default-stop-field')),
        'Kézi megálló offline',
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        CommutePlanService.instance
            .getCached('inst::student1')
            .resolveForDate(DateTime(2026, 12, 14))
            .schedule
            .defaultBoardingStop,
        'Kézi megálló offline',
      );
    });
  });

  group('Workstream 2: MenetrendGO settings cleanup', () {
    testWidgets('MenetrendGO settings omits Napi ingázási beállítások',
        (tester) async {
      final prefs = const UserProfilePrefs().withExtra('demoModeEnabled', true);
      UserProfilePrefs.syncActiveGlobals(prefs);
      final settings = SettingsProvider(initialPrefs: prefs);
      final theme = ThemeProvider(settings);
      final commute = CommuteProvider(settings);

      await tester.pumpWidget(
        AppProvidersScope(
          settings: settings,
          theme: theme,
          commute: commute,
          child: MaterialApp(
            theme: OledTheme.buildTheme(prefs: prefs),
            home: AppSettingsScreen(
              session: _testSession(),
              student: null,
              kretaClient: KretaClient(),
              prefs: prefs,
              onPrefsChanged: (_) {},
              onLogout: () async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('MenetrendGO'),
        250.0,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.drag(
        find.byType(Scrollable).first,
        const Offset(0, 120),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('MenetrendGO'));
      await tester.pumpAndSettle();

      expect(find.text('Útvonal & címek'), findsOneWidget);
      expect(find.text('Napi ingázási beállítások'), findsNothing);
    });
  });

  group('Workstream 3: Wide iOS Home Liquid Glass filter pill', () {
    testWidgets('Home filter bar uses 12.0dp horizontal inset on iOS',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      try {
        final prefs =
            const UserProfilePrefs().withExtra('demoModeEnabled', true);
        UserProfilePrefs.syncActiveGlobals(prefs);
        final settings = SettingsProvider(initialPrefs: prefs);
        final theme = ThemeProvider(settings);
        final commute = CommuteProvider(settings);

        await tester.pumpWidget(
          AppProvidersScope(
            settings: settings,
            theme: theme,
            commute: commute,
            child: MaterialApp(
              theme: OledTheme.buildTheme(prefs: prefs),
              home: HomeScreen(
                initialSession: _testSession(),
                kretaClient: KretaClient(),
                prefs: prefs,
                onPrefsChanged: (_) {},
                onLogout: () async {},
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));

        final barFinder = find.byType(LiquidBubbleTabBar).first;
        final barWidget = tester.widget<LiquidBubbleTabBar>(barFinder);
        expect(barWidget.padding, const EdgeInsets.symmetric(horizontal: 12.0));
        expect(barWidget.height, 44.0);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  group('Workstream 4: Floating modal keyboard avoidance', () {
    testWidgets(
        'FrostedBottomSheetSurface lifts above viewInsets and constrains maxHeight dynamically',
        (tester) async {
      const prefs = UserProfilePrefs();
      await tester.pumpWidget(
        MaterialApp(
          theme: OledTheme.buildTheme(prefs: prefs),
          home: const MediaQuery(
            data: MediaQueryData(
              size: Size(390, 844),
              padding: EdgeInsets.only(top: 44, bottom: 34),
              viewInsets: EdgeInsets.only(bottom: 300),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: FrostedBottomSheetSurface(
                  prefs: prefs,
                  child: SizedBox(
                    height: 600,
                    child: Center(child: Text('ModalForm')),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final animatedPadding = tester.widget<AnimatedPadding>(
        find
            .descendant(
              of: find.byType(FrostedBottomSheetSurface),
              matching: find.byType(AnimatedPadding),
            )
            .first,
      );
      expect(animatedPadding.duration, const Duration(milliseconds: 220));
      expect(
        animatedPadding.padding.resolve(TextDirection.ltr),
        const EdgeInsets.fromLTRB(12.0, 0.0, 12.0, 312.0),
      );

      final rect = tester.getRect(find.byType(Material).last);
      // 844 - 300 - 44 - 24 = 476 maxHeight
      expect(rect.height, lessThanOrEqualTo(476.01));
      // Card bottom edge must stay at or above y = 844 - 312 = 532
      expect(rect.bottom, lessThanOrEqualTo(532.01));
    });
  });

  group('Workstream 5: Live /api/tickets/status sync, persistence & notes', () {
    test(
        'Persists ticket ID from POST {ok:true,id}, syncs GET /api/tickets/status?ids=..., and renders localized labels + note',
        () async {
      var requestedStatusUri = Uri();
      var serverStatus = 'open';
      var serverNote = '';

      final mockClient = MockClient((req) async {
        if (req.method == 'POST' && req.url.path == '/api/tickets') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'ok': true,
              'id': 'TCK-9001',
            }),
            201,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }
        if (req.method == 'GET' && req.url.path == '/api/tickets/status') {
          requestedStatusUri = req.url;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'tickets': <String, dynamic>{
                'TCK-9001': <String, dynamic>{
                  'status': serverStatus,
                  'priority': 'high',
                  'note': serverNote,
                },
              },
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
      final token = await service.getReporterToken();

      final submitRes = await BugReportService.submitTicket(
        reporter: 'M. Teszt',
        category: 'Hiba / Bug',
        description: 'Kipróbáljuk az élő státusz szinkronizálást.',
        appVersion: '4.0',
        osVersion: 'iOS',
        themeMode: 'Sötét • Liquid Glass',
        reporterToken: token,
        client: mockClient,
      );
      expect(submitRes.success, isTrue);
      expect(submitRes.ticket, isNotNull);
      expect(submitRes.ticket!.id, 'TCK-9001');
      expect(submitRes.ticket!.displayStatusLabel, 'Nyitott');

      await service.saveLocalTicket(submitRes.ticket!);
      expect(
        await const TokenStorageService().loadSubmittedTicketIds(),
        contains('TCK-9001'),
      );

      for (final entry in <String, String>{
        'open': 'Nyitott',
        'in_progress': 'Folyamatban',
        'resolved': 'Megoldva',
        'closed': 'Lezárva',
      }.entries) {
        serverStatus = entry.key;
        serverNote =
            entry.key == 'resolved' ? 'Javítva a következő frissítésben!' : '';

        final synced = await service.fetchMyTickets();
        expect(requestedStatusUri.path, '/api/tickets/status');
        expect(requestedStatusUri.queryParameters['ids'], 'TCK-9001');
        expect(synced.fromServer, isTrue);
        expect(synced.tickets.first.displayStatusLabel, entry.value);
        expect(synced.tickets.first.priority, 'high');
        if (entry.key == 'resolved') {
          expect(
            synced.tickets.first.adminReply,
            'Javítva a következő frissítésben!',
          );
        }
      }

      // Offline fallback still surfaces cached ticket state safely.
      final offlineService = TicketService(
        client: MockClient((_) async => throw const SocketException('Offline')),
      );
      final offlineSync = await offlineService.fetchMyTickets();
      expect(offlineSync.fromServer, isFalse);
      expect(offlineSync.tickets.single.id, 'TCK-9001');
      expect(offlineSync.tickets.single.displayStatusLabel, 'Lezárva');
    });

    testWidgets('BugReportSheet displays Nyitott/Megoldva badges and note callout',
        (tester) async {
      final mockClient = MockClient((req) async {
        if (req.method == 'GET' && req.url.path == '/api/tickets/status') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'tickets': <String, dynamic>{
                'TCK-77': <String, dynamic>{
                  'status': 'resolved',
                  'priority': 'medium',
                  'note': 'Szia, kijavítottuk!',
                },
              },
            }),
            200,
          );
        }
        return http.Response('Not Found', 404);
      });

      final service = TicketService(client: mockClient);
      await service.saveLocalTicket(
        BugTicket(
          id: 'TCK-77',
          title: 'Billentyűzet takarás',
          category: 'UI / Megjelenés',
          description: 'A popup felcsúszik a billentyűzet fölé.',
          status: BugTicketStatus.submitted,
          rawStatus: 'open',
          createdAt: DateTime(2026, 12, 12, 10, 0),
          updatedAt: DateTime(2026, 12, 12, 10, 0),
        ),
      );

      const prefs = UserProfilePrefs();
      await tester.pumpWidget(
        MaterialApp(
          theme: OledTheme.buildTheme(prefs: prefs),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showBugReportSheet(
                  ctx,
                  student: null,
                  prefs: prefs,
                  ticketService: service,
                  initialTab: 1,
                ),
                child: const Text('OpenTickets'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('OpenTickets'));
      await tester.pumpAndSettle();

      expect(find.text('Megoldva'), findsOneWidget);
      expect(find.text('Válasz: Szia, kijavítottuk!'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('bug-ticket-card-TCK-77')));
      await tester.pumpAndSettle();

      expect(find.text('Fejlesztői válasz'), findsOneWidget);
      expect(find.text('Szia, kijavítottuk!'), findsOneWidget);
    });
  });

  group('iOS-only modal solid surface, bottom anchoring & zero BackdropFilter', () {
    testWidgets(
        'FrostedBottomSheetSurface uses solid 0xF5141816 OLED surface, zero BackdropFilter, and anchors flush to bottom with internal safe area padding on iOS',
        (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        final prefs = const UserProfilePrefs()
            .withExtra('liquidGlassEnabled', true)
            .withExtra('followSystemTheme', false);
        await tester.pumpWidget(
          MaterialApp(
            theme: OledTheme.buildTheme(prefs: prefs),
            darkTheme: OledTheme.buildTheme(prefs: prefs),
            themeMode: ThemeMode.dark,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                padding: EdgeInsets.only(top: 44, bottom: 34),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: FrostedBottomSheetSurface(
                    prefs: prefs,
                    child: const SizedBox(
                      height: 220,
                      child: Center(child: Text('IosModalCard')),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(BackdropFilter), findsNothing);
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
          EdgeInsets.zero,
        );

        final decoratedContainer = tester
            .widgetList<Container>(
              find.descendant(
                of: find.byType(FrostedBottomSheetSurface),
                matching: find.byType(Container),
              ),
            )
            .firstWhere(
              (c) =>
                  c.decoration is BoxDecoration &&
                  (c.decoration! as BoxDecoration).color ==
                      const Color(0xF5141816),
            );
        final decorated = decoratedContainer.decoration! as BoxDecoration;
        expect(
          decorated.borderRadius,
          const BorderRadius.vertical(top: Radius.circular(28.0)),
        );
        expect(
          decoratedContainer.padding?.resolve(TextDirection.ltr).bottom,
          closeTo(34.0, 0.1),
        );
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });
}
