import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tinta_naplo/providers/app_providers.dart';
import 'package:tinta_naplo/screens/about_app_screen.dart';
import 'package:tinta_naplo/screens/more_screen.dart';
import 'package:tinta_naplo/screens/notifications_settings_screen.dart';
import 'package:tinta_naplo/services/demo_data_service.dart';
import 'package:tinta_naplo/services/github_updater_service.dart';
import 'package:tinta_naplo/services/kreta_client.dart';
import 'package:tinta_naplo/services/kreta_notification_service.dart';
import 'package:tinta_naplo/services/token_storage_service.dart';
import 'package:tinta_naplo/theme/oled_theme.dart';
import 'package:tinta_naplo/widgets/expandable_profile_card.dart';
import 'package:tinta_naplo/widgets/grade_charts.dart';
import 'package:tinta_naplo/widgets/native_ios_glass.dart';
import 'package:tinta_naplo/widgets/tinta_liquid_glass.dart';
import 'package:tinta_naplo/widgets/tinta_toast.dart';

StoredSession _makeSession({
  required String institute,
  required String user,
  required String accessToken,
  required String refreshToken,
  bool expired = false,
}) {
  return StoredSession(
    accessToken: accessToken,
    refreshToken: refreshToken,
    idToken: 'id-$user',
    instituteCode: institute,
    userName: user,
    expiresAt: expired
        ? DateTime.now().subtract(const Duration(minutes: 10))
        : DateTime.now().add(const Duration(hours: 2)),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    UserProfilePrefs.syncActiveGlobals(const UserProfilePrefs());
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TintaToast.dismissCurrent(immediate: true);
    UserProfilePrefs.syncActiveGlobals(const UserProfilePrefs());
  });

  group('Part 1: Genuine Liquid Glass & Single New Splash Screen', () {
    test('buildOpticalGlassImageFilter builds centered magnification + mirror blur', () {
      final filter = buildOpticalGlassImageFilter(
        blurSigma: 5.5,
        zoomFactor: 1.045,
        focalCenter: const Offset(120, 40),
      );
      expect(filter, isNotNull);
    });

    testWidgets(
      'TintaLiquidGlassBox bridges to native iOS UiKitView with transparent hit testing',
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      (tester) async {
        NativeIosLiquidGlassSurface.useNativeIosPlatformViewOverride = true;
        addTearDown(() {
          NativeIosLiquidGlassSurface.useNativeIosPlatformViewOverride = null;
        });
        UserProfilePrefs.syncActiveGlobals(
          const UserProfilePrefs(liquidGlassEnabled: true),
        );
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 200,
                height: 64,
                child: TintaLiquidGlassBox(
                  borderRadius: BorderRadius.all(Radius.circular(20)),
                  child: Center(child: Text('Native Glass')),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.byType(NativeIosLiquidGlassSurface), findsOneWidget);
        final uiKitView = tester.widget<UiKitView>(find.byType(UiKitView));
        expect(uiKitView.viewType, 'tinta/native_liquid_glass');
        expect(
          uiKitView.hitTestBehavior,
          PlatformViewHitTestBehavior.transparent,
        );
      },
    );

    test('Native iOS Swift bridge, pbxproj wiring, LaunchScreen & Android splash assets match overhaul', () {
      expect(File('lib/widgets/tinta_splash_overlay.dart').existsSync(), isFalse);
      expect(
        File('android/app/src/main/res/drawable/transparent_splash_icon.xml')
            .existsSync(),
        isFalse,
      );
      expect(
        File('android/app/src/main/res/drawable-v23/launch_background.xml')
            .existsSync(),
        isTrue,
      );

      final swiftSource =
          File('ios/Runner/NativeLiquidGlassView.swift').readAsStringSync();
      expect(swiftSource, contains('FlutterPlatformViewFactory'));
      expect(swiftSource, contains('GlassEffectContainer'));
      expect(swiftSource, contains('.glassEffect('));
      expect(swiftSource, contains('UIHostingController'));
      expect(swiftSource, contains('isUserInteractionEnabled = false'));
      expect(swiftSource, contains('.ultraThinMaterial'));

      final pbxproj =
          File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
      expect(pbxproj, contains('NativeLiquidGlassView.swift'));

      final appDelegate =
          File('ios/Runner/AppDelegate.swift').readAsStringSync();
      expect(appDelegate, contains('tinta/native_liquid_glass'));
      expect(appDelegate, contains('NativeLiquidGlassViewFactory'));
    });
  });

  group('Part 2: Symmetrical Profile Header, Isolated Accounts, Grade 3 Color & Calculator', () {
    testWidgets(
      'Profile popup header has left Hibabejelentés, right quick-switch avatar when 2+ accounts exist, and NO Fiók hozzáadása button',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final s1 = _makeSession(
          institute: 'klik-01',
          user: 'anna',
          accessToken: 'acc1',
          refreshToken: 'ref1',
        );
        final s2 = _makeSession(
          institute: 'klik-02',
          user: 'bence',
          accessToken: 'acc2',
          refreshToken: 'ref2',
        );
        final storage = const TokenStorageService();
        await storage.upsertSavedAccount(
          s1,
          studentName: 'Kovács Anna',
          instituteName: 'Első Gimnázium',
        );
        await storage.upsertSavedAccount(
          s2,
          studentName: 'Nagy Bence',
          instituteName: 'Második Technikum',
          setAsActive: false,
        );
        final settings = SettingsProvider(storage: storage);
        addTearDown(settings.dispose);
        settings.onSwitchAccount = (_) async {};
        settings.updateSavedAccounts(await storage.loadSavedAccounts());
        await settings.setActiveAccountKey(
          TokenStorageService.accountKeyForSession(s1),
        );
        await settings.updatePrefs(
          settings.prefs.withAccountNickname(
            TokenStorageService.accountKeyForSession(s2),
            'BenceAlt',
          ),
        );

        await tester.pumpWidget(
          AppProvidersScope(
            settings: settings,
            theme: ThemeProvider(settings),
            commute: CommuteProvider(settings),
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

        expect(
          find.byKey(const ValueKey<String>('profile-add-account-btn')),
          findsNothing,
        );
        expect(find.text('Fiók hozzáadása'), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('profile-header-bug-report-btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('profile-quick-switch-btn')),
          findsOneWidget,
        );
      },
    );

    test('Nickname & photo path isolate strictly per account key across switches', () {
      const keyA = 'klik-01|anna';
      const keyB = 'klik-02|bence';

      var prefs = const UserProfilePrefs();
      prefs = prefs.withAccountNickname(keyA, 'Anni');
      prefs = prefs.withAccountPhotoPath(keyA, '/tmp/avatar_anna.jpg');
      prefs = prefs.withAccountNickname(keyB, 'Beni');
      prefs = prefs.withAccountPhotoPath(keyB, '/tmp/avatar_bence.png');

      final projA = prefs.scopedForAccount(keyA);
      final projB = prefs.scopedForAccount(keyB);

      expect(projA.nickname, 'Anni');
      expect(projA.customPhotoPath, '/tmp/avatar_anna.jpg');
      expect(projB.nickname, 'Beni');
      expect(projB.customPhotoPath, '/tmp/avatar_bence.png');
    });

    test('Switching saved accounts preserves both refreshTokens cleanly without false expiration', () async {
      final storage = const TokenStorageService();
      final s1 = _makeSession(
        institute: 'klik-01',
        user: 'anna',
        accessToken: 'acc1',
        refreshToken: 'ref1-keep',
      );
      final s2 = _makeSession(
        institute: 'klik-02',
        user: 'bence',
        accessToken: 'acc2',
        refreshToken: 'ref2-keep',
      );

      await storage.upsertSavedAccount(s1, studentName: 'Kovács Anna');
      await storage.upsertSavedAccount(s2, studentName: 'Nagy Bence', setAsActive: false);

      final switchedTo2 = await storage.switchActiveAccount(
        TokenStorageService.accountKeyForSession(s2),
      );
      expect(switchedTo2, isNotNull);
      expect(switchedTo2!.refreshToken, 'ref2-keep');

      final switchedBackTo1 = await storage.switchActiveAccount(
        TokenStorageService.accountKeyForSession(s1),
      );
      expect(switchedBackTo1, isNotNull);
      expect(switchedBackTo1!.refreshToken, 'ref1-keep');

      final savedAll = await storage.loadSavedAccounts();
      expect(savedAll.length, 2);
      expect(
        savedAll.every((a) => a.session.refreshToken.trim().isNotEmpty),
        isTrue,
      );
    });

    test('Grade 3 default color is distinct warm yellow 0xFFEAB308 vs Grade 2 orange and Grade 1 red', () {
      final c1 = OledTheme.gradeColor(1).toARGB32();
      final c2 = OledTheme.gradeColor(2).toARGB32();
      final c3 = OledTheme.gradeColor(3).toARGB32();
      expect(c3, 0xFFEAB308);
      expect(c2, 0xFFF97316);
      expect(c1, 0xFFEF4444);
      expect(<int>{c1, c2, c3}.length, 3);
    });

    testWidgets('SubjectGradeBreakdownStrip displays 5..1 counts cleanly across all grades', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SubjectGradeBreakdownStrip(
              counts: <int, int>{5: 8, 4: 4, 3: 2, 2: 1, 1: 0},
              prefs: UserProfilePrefs(),
            ),
          ),
        ),
      );
      expect(find.text('5'), findsOneWidget);
      expect(find.text('8x'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('2x'), findsOneWidget);
    });

    test('Android notification large icon & Wear OS Christmas Mode cover all required native files', () {
      final dispatcherKt = File(
        'android/app/src/main/kotlin/hu/mlnlbrt/tintanaplo/KretaNotificationDispatcher.kt',
      ).readAsStringSync();
      expect(dispatcherKt, contains('setLargeIcon'));
      expect(dispatcherKt, contains('resolveActiveLauncherIconRes'));
      expect(dispatcherKt, contains('renderLargeIconBitmap'));

      final wearThemeKt = File(
        'wear/src/main/kotlin/hu/mlnlbrt/tintanaplo/wear/ui/theme/TintaWearTheme.kt',
      ).readAsStringSync();
      expect(wearThemeKt, contains('christmasModeEnabled'));
      expect(wearThemeKt, contains('LocalWearChristmasMode'));

      final wearAppKt = File(
        'wear/src/main/kotlin/hu/mlnlbrt/tintanaplo/wear/ui/WearWatchApp.kt',
      ).readAsStringSync();
      expect(wearAppKt, contains('WearChristmasSnowfallOverlay'));

      final wearLoginKt = File(
        'wear/src/main/kotlin/hu/mlnlbrt/tintanaplo/wear/ui/WearLoginScreen.kt',
      ).readAsStringSync();
      expect(wearLoginKt, contains('LocalWearChristmasMode'));
      expect(wearLoginKt, contains('ChristmasCranberry'));

      final wearTileKt = File(
        'wear/src/main/kotlin/hu/mlnlbrt/tintanaplo/wear/tile/TintaTimetableTileService.kt',
      ).readAsStringSync();
      expect(wearTileKt, contains('christmasMode'));
    });
  });

  group('Part 3 & Part 4: Settings Cleanup, OTA Redesign, iOS Compact Layout, Switches & Notifications', () {
    testWidgets(
      'Appearance shows interactive Swipe & Modal Close selectors and accurate Minimalista mód subtitle',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final settings = SettingsProvider(storage: const TokenStorageService());
        addTearDown(settings.dispose);

        await tester.pumpWidget(
          AppProvidersScope(
            settings: settings,
            theme: ThemeProvider(settings),
            commute: CommuteProvider(settings),
            child: MaterialApp(
              home: AppSettingsScreen(
                session: _makeSession(
                  institute: 'klik-test',
                  user: 'teszt',
                  accessToken: 'acc',
                  refreshToken: 'ref',
                ),
                student: null,
                kretaClient: KretaClient(),
                prefs: settings.prefs,
                onPrefsChanged: (next) => settings.updatePrefs(next),
                onLogout: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Megjelenés és témák'));
        await tester.pumpAndSettle();

        final swipeRow = find.byKey(
          const ValueKey<String>('appearance-swipe-target-row'),
        );
        await tester.scrollUntilVisible(
          swipeRow,
          180,
          scrollable: find.byType(Scrollable).first,
        );
        expect(swipeRow, findsOneWidget);
        expect(
          find.byKey(
            const ValueKey<String>('appearance-modal-close-mode-row'),
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining('elmosás és nehéz vizuális effektek nélkül'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Android OTA update dialog renders redesigned hero sheet & Markdown changelog',
      variant: TargetPlatformVariant.only(TargetPlatform.android),
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () {
                      GitHubUpdaterService.showFrostedUpdateDialog(
                        context,
                        currentVersion: '3.2.0',
                        release: GitHubReleaseInfo(
                          tagName: 'v3.3.0',
                          title: 'Tinta Napló v3.3.0',
                          releaseNotes: '## Újdonságok\n- Natív Liquid Glass',
                          htmlUrl: 'https://github.com/mlnlbrt10/tinta-naplo/releases/tag/v3.3.0',
                          apkDownloadUrl: 'https://github.com/mlnlbrt10/tinta-naplo/releases/download/v3.3.0/app.apk',
                          publishedAt: DateTime(2026, 12, 1),
                          apkSizeBytes: 24 * 1024 * 1024,
                        ),
                      );
                    },
                    child: const Text('ShowOTA'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('ShowOTA'));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('ota-update-bottom-sheet')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('ota-update-markdown-notes')),
          findsOneWidget,
        );
        expect(find.text('Új verzió érhető el!'), findsOneWidget);
        expect(find.text('Frissítés most'), findsOneWidget);
      },
    );

    testWidgets(
      'Compact 375pt iOS layout renders NotificationsSettingsScreen & AboutAppScreen without overflow and uses NativeIosGlassSwitch',
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      (tester) async {
        tester.view.physicalSize = const Size(375, 812);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const testChannel = MethodChannel('overhaul_ios_notif_chan');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(testChannel, (call) async => true);
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(testChannel, null);
        });
        final notifService = KretaNotificationService(channel: testChannel);

        await tester.pumpWidget(
          MaterialApp(
            home: NotificationsSettingsScreen(
              prefs: const UserProfilePrefs(liquidGlassEnabled: false),
              notificationService: notifService,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byType(NativeIosGlassSwitch).first,
          140,
          scrollable: find.byType(Scrollable).first,
        );
        expect(tester.takeException(), isNull);
        expect(find.byType(TintaIosSwitch), findsNothing);
        expect(find.byType(NativeIosGlassSwitch), findsWidgets);

        await tester.pumpWidget(
          MaterialApp(
            key: const ValueKey<String>('overhaul-ios-about-root'),
            home: AboutAppScreen(
              prefs: const UserProfilePrefs(),
              onPrefsChanged: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(
          find.text('Forráskód és Névjegy'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Forráskód és Névjegy'), findsOneWidget);
        expect(find.text('Frissítések keresése'), findsNothing);
      },
    );

    test('iOS AppDelegate & KretaNotificationService enable UNUserNotificationCenter foreground notifications', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

      final appDelegate =
          File('ios/Runner/AppDelegate.swift').readAsStringSync();
      expect(appDelegate, contains('UNUserNotificationCenter.current().delegate = self'));
      expect(appDelegate, contains('userNotificationCenter'));
      expect(appDelegate, contains('willPresent'));
      expect(appDelegate, contains('hu.mlnlbrt.tintanaplo/notifications'));
      expect(appDelegate, contains('hasNotificationPermissions'));
      expect(appDelegate, contains('requestNotificationPermissions'));
      expect(appDelegate, contains('consumePendingNotificationPayload'));
      expect(appDelegate, contains('showNotification'));

      const channel = MethodChannel('hu.mlnlbrt.tintanaplo/notifications');
      final recorded = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        recorded.add(call);
        if (call.method == 'hasNotificationPermissions' ||
            call.method == 'requestNotificationPermissions') {
          return true;
        }
        return true;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final granted =
          await KretaNotificationService.instance.hasNotificationPermissions();
      expect(granted, isTrue);

      await KretaNotificationService.instance.showNotification(
        notificationId: 42,
        category: KretaNotificationCategory.newGrade,
        title: 'Új jegy',
        body: 'Matematika: 5 (Jeles)',
      );
      expect(recorded.map((c) => c.method), contains('showNotification'));
      final showCall =
          recorded.firstWhere((c) => c.method == 'showNotification');
      final args = showCall.arguments as Map<Object?, Object?>;
      expect(args['presentBanner'], isTrue);
      expect(args['presentAlert'], isTrue);
      expect(args['notificationId'], 42);
    });
  });
}
