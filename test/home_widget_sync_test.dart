import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:tinta_naplo/providers/app_providers.dart';
import 'package:tinta_naplo/screens/developer_options_screen.dart';
import 'package:tinta_naplo/screens/more_screen.dart';
import 'package:tinta_naplo/services/home_widget_sync_service.dart';
import 'package:tinta_naplo/services/kreta_client.dart';
import 'package:tinta_naplo/services/token_storage_service.dart';
import 'package:tinta_naplo/services/wear_sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Lesson _makeLesson({
  required String uid,
  required int period,
  required String subjectName,
  required DateTime start,
  required DateTime end,
  String? room = 'Lab-3',
  String? teacher = 'Nagy Péter',
  String? substituteTeacher,
  bool cancelled = false,
}) {
  return Lesson(
    uid: uid,
    date: start.toIso8601String(),
    start: start,
    end: end,
    name: subjectName,
    lessonNumber: period,
    teacher: teacher,
    substituteTeacher: substituteTeacher,
    subject: Subject(
      uid: 'subj_$uid',
      name: subjectName,
      category: NameUidDesc(uid: 'cat', name: 'cat', description: 'cat'),
      sortIndex: period,
    ),
    roomName: room,
    type: NameUidDesc(uid: 'type', name: 'Tanóra', description: 'Tanóra'),
    state: NameUidDesc(
      uid: 'st',
      name: cancelled ? 'Elmaradt' : 'Megtartott',
      description: cancelled ? 'Elmaradt' : 'Megtartott',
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

class _FakeWearSync extends WearSyncService {
  _FakeWearSync() : super();

  @override
  Future<WearConnectionStatus> getConnectionStatus() async =>
      WearConnectionStatus.disconnected;
}

class _MockHomeWidgetBridge {
  final List<MethodCall> calls = <MethodCall>[];
  bool permissionGranted = true;
  bool canPromoteNotifications = true;
  bool openedPromotionSettings = false;
  bool pendingOpenTimetable = false;

  late final MethodChannel channel = MethodChannel(
    'hu.mlnlbrt.tintanaplo/home_widget_test_${identityHashCode(this)}',
  );

  void attach() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
      calls.add(call);
      switch (call.method) {
        case 'syncTimetableData':
          return true;
        case 'setLiveActivityEnabled':
          final args = call.arguments as Map<Object?, Object?>;
          final enabled = args['enabled'] == true;
          return enabled ? permissionGranted : true;
        case 'refreshLiveUpdateNow':
          return true;
        case 'canPostPromotedNotifications':
          return canPromoteNotifications;
        case 'openPromotedNotificationSettings':
          openedPromotionSettings = true;
          return true;
        case 'consumePendingOpenTimetableTab':
          final res = pendingOpenTimetable;
          pendingOpenTimetable = false;
          return res;
      }
      return null;
    });
  }

  void detach() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  group('HomeWidgetSyncService serialization & bridge', () {
    test('serializes today and next school day lessons cleanly', () async {
      final bridge = _MockHomeWidgetBridge()..attach();
      addTearDown(bridge.detach);

      final service = HomeWidgetSyncService.forTest(bridge.channel);
      final now = DateTime(2026, 11, 18, 9, 55);
      final todayLesson = _makeLesson(
        uid: 'l_today_1',
        period: 2,
        subjectName: 'Adatbázis-kezelés',
        start: DateTime(2026, 11, 18, 9, 40),
        end: DateTime(2026, 11, 18, 10, 25),
        room: 'Lab-3',
        teacher: 'Kovács Anna',
        substituteTeacher: 'Szabó Béla',
      );
      final nextDayLesson = _makeLesson(
        uid: 'l_tomorrow_1',
        period: 1,
        subjectName: 'Matematika',
        start: DateTime(2026, 11, 19, 8, 0),
        end: DateTime(2026, 11, 19, 8, 45),
        room: '204',
        cancelled: true,
      );
      final staleYesterday = _makeLesson(
        uid: 'l_past',
        period: 1,
        subjectName: 'Történelem',
        start: DateTime(2026, 11, 17, 8, 0),
        end: DateTime(2026, 11, 17, 8, 45),
      );

      final prefs = const UserProfilePrefs(
        seedColorValue: 0xFF22C55E,
      ).withLiveActivityEnabled(true);

      final ok = await service.syncFromLessons(
        [staleYesterday, todayLesson, nextDayLesson],
        prefs: prefs,
        nowOverride: now,
      );

      expect(ok, isTrue);
      expect(bridge.calls, hasLength(1));
      expect(bridge.calls.single.method, 'syncTimetableData');

      final args = bridge.calls.single.arguments as Map<Object?, Object?>;
      expect(args['accentColorArgb'], 0xFF22C55E);
      expect(args['liveActivityEnabled'], isTrue);

      final decoded =
          jsonDecode(args['timetableJson'] as String) as Map<String, dynamic>;
      final lessons = (decoded['lessons'] as List<dynamic>)
          .cast<Map<String, dynamic>>();

      // Yesterday's lesson excluded; today's & tomorrow's lessons present
      expect(lessons, hasLength(2));
      expect(lessons[0]['period'], 2);
      expect(lessons[0]['subject'], 'Adatbázis-kezelés');
      expect(lessons[0]['room'], 'Lab-3');
      expect(lessons[0]['teacher'], 'Szabó Béla');
      expect(lessons[0]['substituted'], isTrue);
      expect(lessons[0]['cancelled'], isFalse);

      expect(lessons[1]['period'], 1);
      expect(lessons[1]['subject'], 'Matematika');
      expect(lessons[1]['cancelled'], isTrue);
    });

    test('setLiveActivityEnabled respects permission denial', () async {
      final bridge = _MockHomeWidgetBridge()
        ..permissionGranted = false
        ..attach();
      addTearDown(bridge.detach);

      final service = HomeWidgetSyncService.forTest(bridge.channel);
      final denied = await service.setLiveActivityEnabled(true);
      expect(denied, isFalse);

      bridge.permissionGranted = true;
      final granted = await service.setLiveActivityEnabled(true);
      expect(granted, isTrue);
    });
  });

  group('Appearance Live Activity toggle & Developer Options cleanup', () {
    testWidgets(
      'DeveloperIntegrationsSubPage omits duplicate Live Activity switch and Appearance toggles Live Activity cleanly',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final bridge = _MockHomeWidgetBridge()..attach();
        addTearDown(bridge.detach);
        const realChannel = MethodChannel('hu.mlnlbrt.tintanaplo/home_widget');
        final realCalls = <MethodCall>[];
        const realCanPromote = false;
        var openedPromotion = false;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(realChannel, (MethodCall call) async {
          realCalls.add(call);
          switch (call.method) {
            case 'syncTimetableData':
              return true;
            case 'setLiveActivityEnabled':
              return true;
            case 'refreshLiveUpdateNow':
              return true;
            case 'canPostPromotedNotifications':
              return realCanPromote;
            case 'openPromotedNotificationSettings':
              openedPromotion = true;
              return true;
          }
          return null;
        });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(realChannel, null);
        });

        final widgetSync = HomeWidgetSyncService.forTest(bridge.channel);
        final settingsProvider = SettingsProvider(
          storage: const TokenStorageService(),
        );
        addTearDown(settingsProvider.dispose);
        await settingsProvider.updatePrefs(
          const UserProfilePrefs().withDemoMode(true),
        );

        // DeveloperIntegrationsSubPage must NOT contain dev-live-activity-switch anymore
        await tester.pumpWidget(
          AppProvidersScope(
            settings: settingsProvider,
            theme: ThemeProvider(settingsProvider),
            commute: CommuteProvider(settingsProvider),
            child: MaterialApp(
              home: DeveloperIntegrationsSubPage(
                initialPrefs: settingsProvider.prefs,
                wearSyncService: _FakeWearSync(),
                homeWidgetSyncService: widgetSync,
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.byKey(const ValueKey<String>('dev-live-activity-switch')),
          findsNothing,
        );

        // Toggle Live Activity inside AppSettingsScreen -> Megjelenés és témák
        final session = StoredSession(
          accessToken: 'acc',
          refreshToken: 'ref',
          idToken: 'id',
          instituteCode: 'klik-test',
          userName: 'teszt',
          expiresAt: DateTime.now().add(const Duration(hours: 2)),
        );
        await tester.pumpWidget(
          AppProvidersScope(
            settings: settingsProvider,
            theme: ThemeProvider(settingsProvider),
            commute: CommuteProvider(settingsProvider),
            child: ListenableBuilder(
              listenable: settingsProvider,
              builder: (_, __) => MaterialApp(
                home: AppSettingsScreen(
                  session: session,
                  student: null,
                  kretaClient: KretaClient(),
                  prefs: settingsProvider.prefs,
                  onPrefsChanged: (next) => settingsProvider.updatePrefs(next),
                  onLogout: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Megjelenés és témák'));
        await tester.pumpAndSettle();

        final liveSwitch = find.byKey(
          const ValueKey<String>('appearance-live-activity-switch'),
        );
        await tester.scrollUntilVisible(
          liveSwitch,
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(liveSwitch);
        await tester.pumpAndSettle();

        expect(find.text('Live Activity'), findsWidgets);
        await tester.tap(liveSwitch);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(settingsProvider.prefs.liveActivityEnabled, isTrue);
        expect(
          realCalls.map((c) => c.method),
          containsAll(<String>[
            'setLiveActivityEnabled',
            'syncTimetableData',
            'refreshLiveUpdateNow',
            'canPostPromotedNotifications',
          ]),
        );

        expect(find.text('Now Bar engedélyezése'), findsOneWidget);
        await tester.ensureVisible(find.text('Now Bar engedélyezése'));
        await tester.tap(find.text('Now Bar engedélyezése'));
        await tester.pump();
        expect(openedPromotion, isTrue);

        realCalls.clear();
        final refreshBtn = find.byKey(
          const ValueKey<String>('appearance-live-activity-refresh-btn'),
        );
        await tester.ensureVisible(refreshBtn);
        await tester.tap(refreshBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          realCalls.map((c) => c.method),
          containsAll(<String>['syncTimetableData', 'refreshLiveUpdateNow']),
        );
      },
    );
  });
}
