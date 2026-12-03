import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tinta_naplo/main.dart' as app_main;
import 'package:tinta_naplo/providers/app_providers.dart';
import 'package:tinta_naplo/screens/more_screen.dart';
import 'package:tinta_naplo/services/demo_data_service.dart';
import 'package:tinta_naplo/services/kreta_client.dart';
import 'package:tinta_naplo/services/kreta_notification_service.dart';
import 'package:tinta_naplo/services/ticket_service.dart';
import 'package:tinta_naplo/services/token_storage_service.dart';
import 'package:tinta_naplo/widgets/christmas_snow_overlay.dart';
import 'package:tinta_naplo/widgets/expandable_profile_card.dart';

StoredSession _testSession({
  String inst = 'klik-test',
  String user = 'diak1',
}) =>
    StoredSession(
      accessToken: 'acc-$user',
      refreshToken: 'ref-$user',
      idToken: 'id-$user',
      instituteCode: inst,
      userName: user,
      expiresAt: DateTime.now().add(const Duration(hours: 2)),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    UserProfilePrefs.syncActiveGlobals(const UserProfilePrefs());
  });

  group('1. Interactive Physics-Reactive Snowfall & Brushable Card Snow', () {
    testWidgets(
      '32 snowBuckets localize Gaussian brushing, emit 5-8 burst particles (<= 75 total), refill over ~20s, and use passive Listener without blocking scroll or onTap',
      (tester) async {
        final controller = SnowAccumulationController(particleCount: 56, seed: 11);
        addTearDown(controller.dispose);

        expect(controller.particles.length, 56);

        final scrollController = ScrollController();
        addTearDown(scrollController.dispose);
        var cardTapped = false;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ChristmasSnowOverlay(
                enabled: true,
                controller: controller,
                child: ListView(
                  controller: scrollController,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: GestureDetector(
                        onTap: () => cardTapped = true,
                        child: const SnowAccumulatingCard(
                          key: ValueKey<String>('brushable-snow-card'),
                          enabled: true,
                          maxCapHeight: 8.5,
                          child: SizedBox(
                            width: 320,
                            height: 110,
                            child: Center(child: Text('Kártya tartalom')),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 1200),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 32));

        // Passive Listener only on card/overlay (never GestureDetector on SnowAccumulatingCard).
        expect(
          find.byKey(const ValueKey<String>('snow-card-brush-listener')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('christmas-snow-wind-listener')),
          findsOneWidget,
        );
        final cardListener = tester.widget<Listener>(
          find.byKey(const ValueKey<String>('snow-card-brush-listener')),
        );
        expect(cardListener.behavior, HitTestBehavior.translucent);

        // Verify 32-segment normalized snowBuckets array.
        expect(controller.targets.length, 1);
        final surface = controller.targets.first;
        expect(surface.snowBuckets.length, 32);

        // Deposit snow evenly across the card top edge.
        for (int s = 0; s < 3; s++) {
          for (double nx = 0.1; nx <= 0.9; nx += 0.08) {
            controller.depositSnowOnTarget(
              surface.key,
              normalizedX: nx,
              amount: 2.8,
            );
          }
        }
        for (int i = 0; i < 25; i++) {
          surface.stepRelaxation(0.05);
        }
        await tester.pump();

        final centerBefore = surface.snowBuckets[16];
        final leftBefore = surface.snowBuckets[5];
        final rightBefore = surface.snowBuckets[26];
        expect(centerBefore, greaterThan(0.5));
        expect(leftBefore, greaterThan(0.3));
        expect(rightBefore, greaterThan(0.3));

        // Card tap still fires cleanly without interruption.
        await tester.tap(find.text('Kártya tartalom'));
        await tester.pump();
        expect(cardTapped, isTrue);

        // Vertical ListView scroll still works smoothly without interruption.
        await tester.drag(find.text('Kártya tartalom'), const Offset(0, -180));
        await tester.pump(const Duration(milliseconds: 32));
        expect(scrollController.offset, greaterThan(80.0));
        await tester.drag(find.byType(ListView), const Offset(0, 220));
        await tester.pump(const Duration(milliseconds: 32));
        expect(scrollController.offset, 0.0);

        // Brush horizontally across the middle of the top edge zone (top + 6px).
        final cardRect = tester.getRect(
          find.byKey(const ValueKey<String>('brushable-snow-card')),
        );
        final startPos = Offset(cardRect.center.dx - 24, cardRect.top + 6);
        final g = await tester.startGesture(startPos, kind: PointerDeviceKind.touch);
        await g.moveBy(const Offset(18, 0));
        await tester.pump(const Duration(milliseconds: 16));
        await g.moveBy(const Offset(18, 0));
        await tester.pump(const Duration(milliseconds: 16));
        await g.up();
        await tester.pump();

        // Center buckets around middle are localized & brushed down; outer left
        // edge bucket remains mostly intact!
        expect(surface.snowBuckets[16], lessThan(centerBefore * 0.45));
        expect(surface.snowBuckets[5], greaterThan(surface.snowBuckets[16]));

        // Burst particles emitted (5..8 per burst), inheriting horizontal swipe velocity,
        // and total active particles stay capped <= 75.
        expect(controller.burstParticles.length, inInclusiveRange(5, 8));
        expect(controller.activeParticleCount, lessThanOrEqualTo(75));
        expect(
          controller.burstParticles.any((bp) => bp.vx > 0),
          isTrue,
        );

        // Additional bursts never breach the 75-particle hard cap.
        for (int b = 0; b < 6; b++) {
          controller.emitBrushBurst(
            overlayPosition: cardRect.topCenter,
            velocityX: 250.0,
            count: 8,
          );
        }
        expect(controller.activeParticleCount, lessThanOrEqualTo(75));

        // Burst particles fall downward under gravity & expire cleanly;
        // cleared snow buckets gradually refill over ~20 seconds.
        final clearedSnapshot = surface.snowBuckets[16];
        for (int sec = 0; sec < 100; sec++) {
          surface.stepRelaxation(0.10);
        }
        expect(surface.snowBuckets[16], greaterThan(clearedSnapshot + 0.15));
      },
    );

    test('Top-level passive touch-repulsion wind deflects nearby flakes within 90px', () {
      final controller = SnowAccumulationController(particleCount: 20, seed: 3);
      addTearDown(controller.dispose);

      final nearFlake = controller.particles.first;
      nearFlake.x = 0.50;
      nearFlake.y = 0.50;
      nearFlake.velX = 0.0;
      nearFlake.velY = 0.0;

      controller.updateTouchPointer(const Offset(200, 390), delta: const Offset(12, 0));
      controller.stepFrame(
        dtSeconds: 0.016,
        viewportSize: const Size(400, 800),
      );

      expect(nearFlake.velX.abs() + nearFlake.velY.abs(), greaterThan(0.01));
    });
  });

  group('2. Single Left Notification Icon Only (Android)', () {
    test('KretaNotificationDispatcher & MainActivity use single left icon (MessagingStyle + Person) and clean monochrome small icon', () {
      final dispatcher = File(
        'android/app/src/main/kotlin/hu/mlnlbrt/tintanaplo/KretaNotificationDispatcher.kt',
      ).readAsStringSync();

      expect(dispatcher, contains('NotificationCompat.MessagingStyle'));
      expect(dispatcher, contains('IconCompat.createWithBitmap'));
      expect(dispatcher, contains('setLargeIcon(null as Bitmap?)'));
      expect(dispatcher, contains('applySingleLeftIconStyle'));

      // Standard resolveSmallIconRes returns clean monochrome R.drawable.ic_notification.
      final smallIconFnMatch = RegExp(
        r'fun resolveSmallIconRes[\s\S]*?\}',
      ).firstMatch(dispatcher);
      expect(smallIconFnMatch, isNotNull);
      expect(smallIconFnMatch!.group(0), contains('R.drawable.ic_notification'));
      expect(
        smallIconFnMatch.group(0),
        isNot(contains('ic_notification_christmas')),
      );

      final mainActivity = File(
        'android/app/src/main/kotlin/hu/mlnlbrt/tintanaplo/MainActivity.kt',
      ).readAsStringSync();
      expect(mainActivity, contains('applySingleLeftIconStyle'));

      UserProfilePrefs.syncActiveGlobals(
        const UserProfilePrefs(christmasModeEnabled: true),
      );
      expect(
        KretaNotificationService.resolveActiveNotificationIconPreset(),
        anyOf('icon_christmas_cookies_red', 'icon_christmas_cookies_oled'),
      );
    });
  });

  group('3. Remove Redundant Fiókok Card from Profile Popup', () {
    testWidgets('Profile sheet omits Fiókok list card while preserving top-right user switcher & Watch/Schedule/Settings cards', (tester) async {
      final s1 = _testSession(inst: 'klik-01', user: 'anna');
      final s2 = _testSession(inst: 'klik-02', user: 'bence');
      final settings = SettingsProvider(
        storage: const TokenStorageService(),
        initialPrefs: const UserProfilePrefs(),
      );
      settings.updateSavedAccounts([
        SavedKretaAccount(
          accountKey: TokenStorageService.accountKeyForSession(s1),
          session: s1,
          studentName: 'Nagy Anna',
          instituteName: 'Fazekas',
        ),
        SavedKretaAccount(
          accountKey: TokenStorageService.accountKeyForSession(s2),
          session: s2,
          studentName: 'Nagy Bence',
          instituteName: 'Radnóti',
        ),
      ]);
      settings.onSwitchAccount = (_) async {};
      settings.onRemoveAccount = (_) async {};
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
            home: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => showStreamlinedProfileSheet(
                    context: context,
                    student: DemoDataService.instance.buildDemoStudent(),
                    session: s1,
                    prefs: settings.prefs,
                    onPrefsChanged: (_) {},
                    onOpenFullSettings: () {},
                  ),
                  child: const Text('OpenProfile'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('OpenProfile'));
      await tester.pumpAndSettle();

      // Fiókok section card is completely removed.
      expect(
        find.byKey(const ValueKey<String>('profile-accounts-section')),
        findsNothing,
      );
      expect(find.textContaining('Fiókok ('), findsNothing);

      // Circular top-right switcher & Tanév rendje / Alkalmazás beállítások remain intact.
      expect(
        find.byKey(const ValueKey<String>('profile-quick-switch-btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('profile-settings-tile')),
        findsOneWidget,
      );
      expect(find.text('Tanév rendje'), findsOneWidget);
    });
  });

  group('4. TicketService Live Sync Resilience (ticket.tintanaplo.hu)', () {
    test('GET sends clean headers (no Content-Type), handles HTML /login redirect, and syncs via per-ID lookup fallback', () async {
      final seenRequests = <http.BaseRequest>[];
      final mockClient = MockClient((req) async {
        seenRequests.add(req);
        // Simulate server without collection GET returning 302 -> /login or 404,
        // while per-ticket GET /api/tickets/:id returns 200 JSON.
        if (req.url.path == '/api/tickets' ||
            req.url.path == '/api/tickets/' ||
            req.url.path == '/api/tickets/mine' ||
            req.url.path == '/tickets') {
          return http.Response(
            '',
            302,
            headers: const <String, String>{'location': '/login'},
          );
        }
        if (req.url.path == '/api/tickets/T-808') {
          expect(req.headers.containsKey('Content-Type'), isFalse);
          expect(req.headers['Accept'], 'application/json');
          expect(req.headers['X-Reporter-Token'], isNotEmpty);
          return http.Response(
            jsonEncode(<String, dynamic>{
              'ticket': <String, dynamic>{
                '_id': 'T-808',
                'title': 'Éles szinkron teszt',
                'category': 'Szinkron',
                'description': 'Állapot frissítve',
                'status': 'in_progress',
                'reply': 'Vizsgáljuk a hibát.',
                'created_at': '2026-12-01T08:00:00Z',
                'updated_at': '2026-12-02T12:00:00Z',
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
          id: 'T-808',
          title: 'Éles szinkron teszt',
          category: 'Szinkron',
          description: 'Állapot frissítve',
          status: BugTicketStatus.submitted,
          createdAt: DateTime(2026, 12, 1, 8, 0),
          updatedAt: DateTime(2026, 12, 1, 8, 0),
        ),
      );

      final result = await service.fetchMyTickets();
      expect(result.fromServer, isTrue);
      expect(result.serverOnline, isTrue);
      expect(result.tickets.length, 1);
      expect(result.tickets.first.status, BugTicketStatus.inProgress);
      expect(result.tickets.first.adminReply, 'Vizsgáljuk a hibát.');
    });

    test('Reports serverOnline=true when /health returns ok:true while ticket GET routes return 404', () async {
      final mockClient = MockClient((req) async {
        if (req.url.path == '/health') {
          return http.Response('{"ok":true}', 200);
        }
        return http.Response('Cannot GET ${req.url.path}', 404);
      });

      final service = TicketService(client: mockClient);
      await service.saveLocalTicket(
        BugTicket(
          id: 'T-10',
          title: 'Teszt',
          category: 'Hiba / Bug',
          description: 'Részletek',
          status: BugTicketStatus.submitted,
          createdAt: DateTime(2026, 12, 1),
          updatedAt: DateTime(2026, 12, 1),
        ),
      );

      final result = await service.fetchMyTickets();
      expect(result.fromServer, isFalse);
      expect(result.endpointUnsupported, isTrue);
      expect(result.serverOnline, isTrue);
    });
  });

  group('5. Seamless Launch / Splash Screen Alignment & Fade', () {
    testWidgets('TintaNaploApp honors initialSplashIconKey at frame 1 with borderless 108x108 icon on #000000 and smooth FadeTransition exit', (tester) async {
      final srcMain = File('lib/main.dart').readAsStringSync();
      expect(srcMain, contains('initialSplashIconKey'));
      expect(srcMain, contains('Duration(milliseconds: 250)'));

      final mainKt = File(
        'android/app/src/main/kotlin/hu/mlnlbrt/tintanaplo/MainActivity.kt',
      ).readAsStringSync();
      expect(mainKt, isNot(contains('setDuration(150L)')));

      await tester.pumpWidget(
        const app_main.TintaNaploApp(
          initialSplashIconKey: 'icon_christmas_cookies_red',
        ),
      );
      await tester.pump();

      expect(
        find.byKey(const ValueKey<String>('tinta-adaptive-splash')),
        findsOneWidget,
      );
      expect(
        find.byKey(
          const ValueKey<String>(
            'tinta-splash-icon-icon_christmas_cookies_red',
          ),
        ),
        findsOneWidget,
      );

      final iconBox = tester.renderObject<RenderBox>(
        find.byKey(
          const ValueKey<String>(
            'tinta-splash-icon-icon_christmas_cookies_red',
          ),
        ),
      );
      expect(iconBox.size, const Size(108, 108));

      // Let async restore + 250ms dissolve & storage timers finish cleanly.
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 3));
    });
  });

  group('6. Vertical Scrolling Inside Message Detail Modal (Üzenetek)', () {
    testWidgets('Long message body scrolls smoothly on vertical drag without bouncing/closing the sheet', (tester) async {
      tester.view.physicalSize = const Size(1080, 1920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final settings = SettingsProvider(initialPrefs: const UserProfilePrefs());
      final theme = ThemeProvider(settings);
      final commute = CommuteProvider(settings);
      addTearDown(() {
        commute.dispose();
        theme.dispose();
        settings.dispose();
      });

      final longParagraphs = List<String>.generate(
        40,
        (i) => 'Bekezdés #${i + 1}: Fontos iskolai tájékoztató a tanév menetéről, rendezvényekről és határidőkről.',
      ).join('\n\n');

      final longMessage = KretaMessage(
        uid: 'msg-long-1',
        sender: 'Igazgatóság',
        subject: 'Részletes tanévi tájékoztató',
        body: longParagraphs,
        sentAt: DateTime(2026, 12, 2, 10, 0),
        isRead: false,
        detailsLoaded: true,
      );

      await tester.pumpWidget(
        AppProvidersScope(
          settings: settings,
          theme: theme,
          commute: commute,
          child: MaterialApp(
            home: Scaffold(
              body: MoreScreen(
                session: _testSession(),
                student: DemoDataService.instance.buildDemoStudent(),
                prefs: const UserProfilePrefs(),
                onPrefsChanged: (_) {},
                onLogout: () {},
                messagesOnly: true,
                initialMessages: <KretaMessage>[longMessage],
                kretaClient: null,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Részletes tanévi tájékoztató'));
      await tester.pumpAndSettle();

      final scrollFinder =
          find.byKey(const ValueKey<String>('message-detail-scroll-view'));
      final dragHandleFinder =
          find.byKey(const ValueKey<String>('message-detail-drag-handle'));
      expect(scrollFinder, findsOneWidget);
      expect(dragHandleFinder, findsOneWidget);

      final scrollWidget = tester.widget<SingleChildScrollView>(scrollFinder);
      expect(scrollWidget.physics, isA<AlwaysScrollableScrollPhysics>());
      expect(
        (scrollWidget.physics as AlwaysScrollableScrollPhysics).parent,
        isA<ClampingScrollPhysics>(),
      );

      final beforeOffset = scrollWidget.controller!.offset;
      expect(beforeOffset, 0.0);

      // Vertical drag upward inside message body scrolls text smoothly.
      await tester.drag(scrollFinder, const Offset(0, -320));
      await tester.pumpAndSettle();
      expect(scrollWidget.controller!.offset, greaterThan(150.0));

      // Vertical drag downward while scrolled scrolls back up without closing modal.
      await tester.drag(scrollFinder, const Offset(0, 120));
      await tester.pumpAndSettle();
      expect(scrollFinder, findsOneWidget);

      // Draining any background async state cleanly.
      await tester.pump(const Duration(seconds: 2));
    });
  });
}
