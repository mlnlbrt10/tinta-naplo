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
import 'package:tinta_naplo/screens/more_screen.dart';
import 'package:tinta_naplo/services/bug_report_service.dart';
import 'package:tinta_naplo/services/dynamic_icon_service.dart';
import 'package:tinta_naplo/services/kreta_client.dart';
import 'package:tinta_naplo/services/ticket_service.dart';
import 'package:tinta_naplo/services/token_storage_service.dart';
import 'package:tinta_naplo/theme/oled_theme.dart';
import 'package:tinta_naplo/widgets/bug_report_sheet.dart';
import 'package:tinta_naplo/widgets/christmas_snow_overlay.dart';

StoredSession _fakeSession() => StoredSession(
      accessToken: 'access-token',
      refreshToken: 'refresh-token',
      idToken: 'id-token',
      instituteCode: 'klik-test',
      expiresAt: DateTime(2027, 1, 1),
      userName: 'teszt.diak',
    );

Student _fakeStudent() => Student(
      uid: 'st-1',
      name: 'Nagy Anna Eszter',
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
      schoolYearUID: 'sy-1',
      guardianList: const [],
      instituteName: 'Teszt Gimnázium',
      instituteCode: 'klik-test',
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

  group('1. Christmas Mode persistence, December auto-enable & festive palette', () {
    test('christmasModeEnabled persists through JSON & respects December default and explicit user opt-out', () {
      const base = UserProfilePrefs();
      expect(base.christmasModeEnabled, isFalse);
      expect(base.christmasModeUserToggled, isFalse);

      // Outside December: stays off
      final nov = base.applySeasonalChristmasDefault(now: DateTime(2026, 11, 28));
      expect(nov.christmasModeEnabled, isFalse);

      // During December with no prior opt-out: enables gracefully
      final dec = base.applySeasonalChristmasDefault(now: DateTime(2026, 12, 12));
      expect(dec.christmasModeEnabled, isTrue);
      expect(dec.christmasModeUserToggled, isFalse);

      // User turns it off explicitly -> stays off even in December!
      final optedOut = dec.withChristmasMode(false, userExplicit: true);
      expect(optedOut.christmasModeEnabled, isFalse);
      expect(optedOut.christmasModeUserToggled, isTrue);

      final roundTripped = UserProfilePrefs.fromJson(optedOut.toJson());
      expect(roundTripped.christmasModeEnabled, isFalse);
      expect(roundTripped.christmasModeUserToggled, isTrue);

      final stillOffInDec =
          roundTripped.applySeasonalChristmasDefault(now: DateTime(2026, 12, 24));
      expect(stillOffInDec.christmasModeEnabled, isFalse);
    });

    test('OledTheme applies tasteful pine green & cranberry palette while preserving pure #000000 OLED canvas', () {
      const oledChristmas = UserProfilePrefs(
        themeStyle: AppThemeStyle.oledPureBlack,
        christmasModeEnabled: true,
        liquidGlassEnabled: false,
      );
      final darkTheme = OledTheme.buildTheme(prefs: oledChristmas);
      expect(darkTheme.scaffoldBackgroundColor, OledTheme.pureBlack);
      expect(darkTheme.colorScheme.primary, OledTheme.christmasGreenDark);
      expect(darkTheme.colorScheme.secondary, OledTheme.christmasRedDark);
      expect(darkTheme.colorScheme.surfaceContainer, OledTheme.christmasSurfaceOled);
      expect(
        OledTheme.isOledBorderlessCardMode(oledChristmas, Brightness.dark),
        isTrue,
      );

      const lightChristmas = UserProfilePrefs(
        themeStyle: AppThemeStyle.light,
        christmasModeEnabled: true,
        liquidGlassEnabled: false,
      );
      final lightTheme = OledTheme.buildTheme(prefs: lightChristmas);
      expect(lightTheme.colorScheme.primary, OledTheme.christmasGreenLight);
      expect(lightTheme.colorScheme.secondary, OledTheme.christmasRedMuted);
    });
  });

  group('2. Dynamic snowfall & real snow accumulation on cards', () {
    testWidgets('SnowAccumulatingCard builds snow cap dynamically and has zero overhead when disabled', (tester) async {
      final controller = SnowAccumulationController(particleCount: 24, seed: 7);
      addTearDown(controller.dispose);

      // Disabled: zero CustomPaint cap overhead
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChristmasSnowOverlay(
              enabled: false,
              controller: controller,
              child: const SnowAccumulatingCard(
                enabled: false,
                child: SizedBox(width: 240, height: 96),
              ),
            ),
          ),
        ),
      );
      expect(
        find.byKey(const ValueKey<String>('snow-accumulating-cap-paint')),
        findsNothing,
      );

      // Enabled: registers target and accumulates snow on hits up to natural cap
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChristmasSnowOverlay(
              enabled: true,
              controller: controller,
              child: const Center(
                child: SnowAccumulatingCard(
                  enabled: true,
                  maxCapHeight: 8.5,
                  child: SizedBox(width: 240, height: 96),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 32));

      expect(
        find.byKey(const ValueKey<String>('snow-accumulating-cap-paint')),
        findsOneWidget,
      );
      expect(controller.targets.length, 1);

      final surface = controller.targets.first;
      expect(surface.maxCurrentDepth, closeTo(0.0, 0.05));

      for (int i = 0; i < 12; i++) {
        controller.depositSnowOnTarget(
          surface.key,
          normalizedX: (i % 5) / 4.0,
          amount: 2.2,
        );
      }
      for (int i = 0; i < 20; i++) {
        surface.stepRelaxation(0.05);
      }
      await tester.pump();
      expect(surface.maxCurrentDepth, greaterThan(2.5));
      expect(surface.maxCurrentDepth, lessThanOrEqualTo(8.5));

      // Melting/resetting clears accumulation cleanly
      controller.resetAll();
      expect(surface.maxCurrentDepth, 0.0);
    });
  });

  group('3. Christmas alternate app icons (final 3 variants only)', () {
    testWidgets(
      'Appearance settings displays only the 3 final Christmas icons and invokes DynamicIconService',
      variant: TargetPlatformVariant.only(TargetPlatform.android),
      (tester) async {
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

        final settings = SettingsProvider();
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
                  onPrefsChanged: (_) {},
                  onLogout: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Megjelenés és témák'));
        await tester.pumpAndSettle();

        final christmasSwitch = find.byKey(
          const ValueKey<String>('appearance-christmas-mode-switch'),
        );
        await tester.scrollUntilVisible(
          christmasSwitch,
          200,
          scrollable: find
              .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              )
              .last,
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Karácsonyi mód (Ünnepi színek és havazás)'),
          findsOneWidget,
        );

        // Scroll to the 3 final Christmas app icon options; obsolete ones are removed
        final xmasCookiesOledCard = find.byKey(
          const ValueKey<String>('app-icon-option-icon_christmas_cookies_oled'),
        );
        await tester.scrollUntilVisible(
          xmasCookiesOledCard,
          240,
          scrollable: find
              .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              )
              .last,
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('app-icon-option-icon_christmas')),
          findsNothing,
        );
        expect(
          find.byKey(
            const ValueKey<String>('app-icon-option-icon_christmas_oled'),
          ),
          findsNothing,
        );
        expect(
          find.byKey(
            const ValueKey<String>('app-icon-option-icon_christmas_lights'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(
            const ValueKey<String>(
              'app-icon-option-icon_christmas_cookies_red',
            ),
          ),
          findsOneWidget,
        );

        await tester.tap(xmasCookiesOledCard);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(settings.prefs.appIconPreset, 'icon_christmas_cookies_oled');
        expect(
          settings.activeAppIconAsset,
          'assets/icons/icon_christmas_cookies_oled.png',
        );
        expect(calls, isNotEmpty);
        expect(calls.last.method, 'setAppIcon');
        expect(
          (calls.last.arguments as Map)['iconName'],
          'icon_christmas_cookies_oled',
        );
        expect(
          (calls.last.arguments as Map)['alias'],
          '.MainActivityIconChristmasCookiesOled',
        );
      },
    );
  });

  group('4. Bug report ticket system (ticket.tintanaplo.hu POST/GET/DELETE)', () {
    test('BugTicketStatus parses all 4 Hungarian and English status variants cleanly', () {
      expect(BugTicketStatus.parse('submitted'), BugTicketStatus.submitted);
      expect(BugTicketStatus.parse('bekuldve'), BugTicketStatus.submitted);
      expect(BugTicketStatus.parse('Beküldve'), BugTicketStatus.submitted);
      expect(BugTicketStatus.submitted.label, 'Beküldve');

      expect(BugTicketStatus.parse('in_progress'), BugTicketStatus.inProgress);
      expect(BugTicketStatus.parse('folyamatban'), BugTicketStatus.inProgress);
      expect(BugTicketStatus.inProgress.label, 'Folyamatban');

      expect(BugTicketStatus.parse('done'), BugTicketStatus.done);
      expect(BugTicketStatus.parse('resolved'), BugTicketStatus.done);
      expect(BugTicketStatus.parse('kesz'), BugTicketStatus.done);
      expect(BugTicketStatus.parse('Kész'), BugTicketStatus.done);
      expect(BugTicketStatus.done.label, 'Kész');

      expect(BugTicketStatus.parse('deleted'), BugTicketStatus.deleted);
      expect(BugTicketStatus.parse('torolve'), BugTicketStatus.deleted);
      expect(BugTicketStatus.parse('Törölve'), BugTicketStatus.deleted);
      expect(BugTicketStatus.deleted.label, 'Törölve');
    });

    test('TicketService executes POST -> GET sync -> DELETE with reporterToken and offline fallback', () async {
      final recordedRequests = <http.BaseRequest>[];
      const serverStatus = 'in_progress';
      var deletedOnServer = false;

      final mockClient = MockClient((req) async {
        recordedRequests.add(req);
        if (req.method == 'POST' && req.url.path == '/api/tickets') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'ticket': <String, dynamic>{
                'id': 'T-901',
                'title': 'Órarend csúszás',
                'category': 'UI / Megjelenés',
                'description': 'Elcsúszik a kártya',
                'status': 'submitted',
                'created_at': '2026-12-01T08:30:00Z',
                'updated_at': '2026-12-01T08:30:00Z',
              },
            }),
            201,
          );
        }
        if (req.method == 'GET' && req.url.path == '/api/tickets') {
          expect(req.url.queryParameters['reporter_token'], isNotEmpty);
          expect(req.headers['X-Reporter-Token'], isNotEmpty);
          return http.Response(
            jsonEncode(<String, dynamic>{
              'tickets': deletedOnServer
                  ? const <dynamic>[]
                  : <Map<String, dynamic>>[
                      <String, dynamic>{
                        'id': 'T-901',
                        'title': 'Órarend csúszás',
                        'category': 'UI / Megjelenés',
                        'description': 'Elcsúszik a kártya',
                        'status': serverStatus,
                        'created_at': '2026-12-01T08:30:00Z',
                        'updated_at': '2026-12-01T10:15:00Z',
                        'admin_reply': 'Javítva a következő verzióban!',
                      },
                    ],
            }),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }
        if (req.method == 'DELETE' && req.url.path == '/api/tickets/T-901') {
          expect(req.url.queryParameters['reporter_token'], isNotEmpty);
          expect(req.headers['X-Reporter-Token'], isNotEmpty);
          deletedOnServer = true;
          return http.Response('', 204);
        }
        return http.Response('Not Found', 404);
      });

      final service = TicketService(client: mockClient);
      final token1 = await service.getReporterToken();
      final token2 = await service.getReporterToken();
      expect(token1, isNotEmpty);
      expect(token2, token1);

      // 1. POST submit
      final submitRes = await BugReportService.submitTicket(
        reporter: 'N. Anna',
        category: 'UI / Megjelenés',
        description: 'Elcsúszik a kártya',
        appVersion: '3.2',
        osVersion: 'Android',
        themeMode: 'OLED Fekete',
        reporterToken: token1,
        client: mockClient,
      );
      expect(submitRes.success, isTrue);
      expect(submitRes.ticket, isNotNull);
      expect(submitRes.ticket!.id, 'T-901');
      expect(submitRes.ticket!.status, BugTicketStatus.submitted);

      await service.saveLocalTicket(submitRes.ticket!);

      // 2. GET live sync
      final synced = await service.fetchMyTickets();
      expect(synced.fromServer, isTrue);
      expect(synced.tickets.length, 1);
      expect(synced.tickets.first.status, BugTicketStatus.inProgress);
      expect(
        synced.tickets.first.adminReply,
        'Javítva a következő verzióban!',
      );

      // 3. Offline fallback returns cached tickets safely
      final offlineService = TicketService(
        client: MockClient((_) async => throw const SocketException('Offline')),
      );
      final offlineSync = await offlineService.fetchMyTickets();
      expect(offlineSync.fromServer, isFalse);
      expect(offlineSync.tickets.length, 1);
      expect(offlineSync.tickets.first.id, 'T-901');

      // 4. DELETE user-owned ticket
      final delRes = await service.deleteTicket('T-901');
      expect(delRes.success, isTrue);
      expect(delRes.syncedWithServer, isTrue);
      expect(deletedOnServer, isTrue);
      expect(await service.loadCachedTickets(), isEmpty);
      expect(
        recordedRequests.any((r) => r.method == 'DELETE'),
        isTrue,
      );
    });

    testWidgets(
      'BugReportSheet renders Beküldött hibajegyeim tab, detail modal, admin reply, and delete confirmation',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        var deleteCalled = false;
        final mockClient = MockClient((req) async {
          if (req.method == 'GET' && req.url.path == '/api/tickets') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'tickets': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': 'T-42',
                    'title': 'Karácsonyi hó teszt',
                    'category': 'Hiba / Bug',
                    'description': 'Részletes teszt hibaleírás a jegyhez.',
                    'status': 'done',
                    'created_at': '2026-12-02T09:00:00Z',
                    'updated_at': '2026-12-02T12:00:00Z',
                    'admin_reply': 'Köszönjük, javítottuk!',
                  },
                ],
              }),
              200,
            );
          }
          if (req.method == 'DELETE' && req.url.path == '/api/tickets/T-42') {
            deleteCalled = true;
            return http.Response('', 204);
          }
          return http.Response('', 200);
        });

        final ticketService = TicketService(client: mockClient);

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => showBugReportSheet(
                      context,
                      student: _fakeStudent(),
                      prefs: const UserProfilePrefs(),
                      httpClient: mockClient,
                      ticketService: ticketService,
                      appVersionLoader: () async => '3.2.0+7003',
                    ),
                    child: const Text('OpenTickets'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('OpenTickets'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Switch to "Beküldött hibajegyeim" tab
        await tester.tap(
          find.byKey(const ValueKey<String>('bug-report-tab-my-tickets')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Karácsonyi hó teszt'), findsOneWidget);
        expect(find.text('Kész'), findsOneWidget);
        expect(find.textContaining('ticket.tintanaplo.hu'), findsNothing);

        // Open ticket detail sheet
        await tester.tap(
          find.byKey(const ValueKey<String>('bug-ticket-card-T-42')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Részletes teszt hibaleírás a jegyhez.'), findsOneWidget);
        expect(find.text('Fejlesztői válasz'), findsOneWidget);
        expect(find.text('Köszönjük, javítottuk!'), findsOneWidget);

        // Tap delete -> confirm dialog
        await tester.tap(
          find.byKey(const ValueKey<String>('bug-ticket-delete-btn')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Biztosan törlöd ezt a hibajegyet?'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey<String>('bug-ticket-delete-confirm')),
        );
        await tester.pumpAndSettle();

        expect(deleteCalled, isTrue);
        expect(find.text('Karácsonyi hó teszt'), findsNothing);
        expect(find.text('Még nincs beküldött hibajegyed'), findsOneWidget);
      },
    );
  });
}
