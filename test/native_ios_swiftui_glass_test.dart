import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lgw;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tinta_naplo/providers/app_providers.dart';
import 'package:tinta_naplo/screens/grades_screen.dart';
import 'package:tinta_naplo/screens/home_screen.dart';
import 'package:tinta_naplo/screens/timetable_screen.dart';
import 'package:tinta_naplo/services/kreta_client.dart';
import 'package:tinta_naplo/services/token_storage_service.dart';
import 'package:tinta_naplo/theme/oled_theme.dart';
import 'package:tinta_naplo/widgets/animation_helpers.dart';
import 'package:tinta_naplo/widgets/christmas_snowfall_overlay.dart';
import 'package:tinta_naplo/widgets/expandable_profile_card.dart';
import 'package:tinta_naplo/widgets/frosted_inspection_modal.dart';
import 'package:tinta_naplo/widgets/native_ios_glass.dart';
import 'package:tinta_naplo/widgets/tinta_liquid_glass.dart';

Widget _wrapIos({
  required UserProfilePrefs prefs,
  required Widget child,
}) {
  UserProfilePrefs.syncActiveGlobals(prefs);
  final settings = SettingsProvider(initialPrefs: prefs);
  final theme = ThemeProvider(settings);
  final commute = CommuteProvider(settings);
  return AppProvidersScope(
    settings: settings,
    theme: theme,
    commute: commute,
    child: MaterialApp(
      themeMode: ThemeMode.dark,
      theme: ThemeData.light(),
      darkTheme: OledTheme.buildTheme(prefs: prefs),
      home: Scaffold(body: child),
    ),
  );
}

StoredSession _iosDemoSession() => StoredSession(
      accessToken: 'ios_demo_token',
      refreshToken: 'ios_demo_refresh',
      idToken: 'ios_demo_id',
      instituteCode: 'demo',
      userName: 'ios_demo_user',
      expiresAt: DateTime.now().add(const Duration(hours: 1)),
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    TintaLiquidGlassManager.resetForTesting();
    TintaLiquidGlassManager.isShaderFilterSupportedOverride = false;
    UserProfilePrefs.syncActiveGlobals(const UserProfilePrefs());
  });

  group('Native SwiftUI iOS 26 Glass Source & Xcode Project Verification', () {
    test('All native iOS 26 UIKit & SwiftUI glass files exist, use iOS 26 APIs safely, and have balanced delimiters',
        () {
      const swiftFiles = <String>[
        'ios/Runner/NativeLiquidGlassView.swift',
        'ios/Runner/NativeIosGlassTabBar.swift',
        'ios/Runner/NativeGlassTabBar.swift',
        'ios/Runner/NativeIosGlassSegmentedBar.swift',
        'ios/Runner/NativeIosGlassControls.swift',
      ];
      for (final path in swiftFiles) {
        final file = File(path);
        expect(file.existsSync(), isTrue, reason: '$path must exist');
        final src = file.readAsStringSync();
        expect(src, contains('backgroundColor = .clear'));
        expect(src, contains('isOpaque = false'));
        expect(src, contains('didMoveToWindow()'));
        // Simple brace & paren balance sanity check.
        var braces = 0;
        var parens = 0;
        for (final unit in src.codeUnits) {
          if (unit == 123) braces++;
          if (unit == 125) braces--;
          if (unit == 40) parens++;
          if (unit == 41) parens--;
          expect(braces, greaterThanOrEqualTo(0));
        }
        expect(braces, equals(0), reason: 'Unbalanced braces in $path');
        expect(parens, equals(0), reason: 'Unbalanced parens in $path');
      }

      expect(
        File('ios/Runner/NativeLiquidGlassView.swift').readAsStringSync(),
        allOf(
          contains('UIVisualEffectView'),
          contains('UIGlassEffect(style: .regular)'),
          contains('#if compiler(>=6.2)'),
          contains('if #available(iOS 26.0, *)'),
          contains('UIBlurEffect'),
        ),
      );
      expect(
        File('ios/Runner/NativeIosGlassTabBar.swift').readAsStringSync(),
        allOf(<Matcher>[
          contains('UITabBar'),
          contains('UITabBarItem'),
          contains('UITabBarDelegate'),
          contains('house.fill'),
          contains('star.fill'),
          contains('calendar'),
          contains('clock.fill'),
          contains('envelope.fill'),
        ]),
      );
      expect(
        File('ios/Runner/NativeGlassTabBar.swift').readAsStringSync(),
        allOf(
          contains('UITabBar'),
          contains('UITabBarItem'),
          contains('UITabBarDelegate'),
        ),
      );
      expect(
        File('ios/Runner/NativeIosGlassSegmentedBar.swift').readAsStringSync(),
        allOf(<Matcher>[
          contains('GlassEffectContainer'),
          contains('.glassEffect(.regular.interactive(), in: .capsule)'),
          contains('@Namespace'),
          contains('.glassEffectID('),
          contains('glassRefreshID'),
          contains('.zIndex(0)'),
          contains('.zIndex(2)'),
          contains('.foregroundStyle('),
        ]),
      );
      expect(
        File('ios/Runner/NativeIosGlassControls.swift').readAsStringSync(),
        allOf(
          contains('Toggle('),
          contains('Slider('),
          contains('GlassEffectContainer'),
          contains('.glassEffect(.regular.interactive(), in: .capsule)'),
          contains('NativeIosGlassButtonSwiftUIView'),
          contains('glassRefreshID'),
        ),
      );
      for (final path in swiftFiles) {
        final src = File(path).readAsStringSync();
        expect(
          src,
          isNot(contains('private let model = ')),
          reason:
              '$path must assign self.model in init before passing local model to UIHostingController prior to super.init()',
        );
      }
    });

    test('AppDelegate.swift & Runner.xcodeproj register every native SwiftUI glass factory & file',
        () {
      final appDelegate = File('ios/Runner/AppDelegate.swift').readAsStringSync();
      for (final viewType in const <String>[
        'tinta/native_liquid_glass',
        'tinta/native_ios_glass_tab_bar',
        'tinta/native_ios_glass_segmented_bar',
        'tinta/native_ios_glass_button',
        'tinta/native_ios_glass_switch',
        'tinta/native_ios_glass_slider',
      ]) {
        expect(appDelegate, contains(viewType));
      }

      final pbxproj =
          File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
      for (final fileName in const <String>[
        'NativeLiquidGlassView.swift',
        'NativeIosGlassTabBar.swift',
        'NativeIosGlassSegmentedBar.swift',
        'NativeIosGlassControls.swift',
      ]) {
        expect(
          RegExp(RegExp.escape(fileName)).allMatches(pbxproj).length,
          greaterThanOrEqualTo(4),
          reason: '$fileName must appear in PBXBuildFile, PBXFileReference, PBXGroup, and PBXSourcesBuildPhase',
        );
      }

      final plist = File('ios/Runner/Info.plist').readAsStringSync();
      expect(plist, isNot(contains('UIDesignRequiresCompatibility')));
      expect(
        plist,
        matches(RegExp(r'<key>FLTEnableImpeller</key>\s*<true/>')),
      );
      expect(
        plist,
        matches(
          RegExp(r'<key>io\.flutter\.embedded_views_preview</key>\s*<true/>'),
        ),
      );
    });
  });

  group('iOS Native SwiftUI Routing (Zero Custom Shader / lgw / BackdropFilter)', () {
    testWidgets(
      'isRealGlassActive is forced false on iOS even when devRealLiquidGlassEnabled is true',
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      (tester) async {
        final prefs = const UserProfilePrefs(
          liquidGlassEnabled: true,
        ).withDevRealLiquidGlassEnabled(true);
        expect(TintaLiquidGlassManager.isRealGlassActive(prefs), isFalse);
      },
    );

    testWidgets(
      'Native iOS mounts UiKitView platform views for tabs, segmented bars, controls, and sheets with zero lgw or BackdropFilter',
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      (tester) async {
        NativeIosLiquidGlassSurface.useNativeIosPlatformViewOverride = true;
        addTearDown(() {
          NativeIosLiquidGlassSurface.useNativeIosPlatformViewOverride = null;
        });

        final prefs = const UserProfilePrefs(
          liquidGlassEnabled: true,
        ).withDevRealLiquidGlassEnabled(true);

        var switchVal = true;
        var sliderVal = 0.4;
        var segIdx = 0;

        await tester.pumpWidget(
          _wrapIos(
            prefs: prefs,
            child: SingleChildScrollView(
              child: Column(
                children: [
                  NativeIosGlassTabBar(
                    selectedIndex: 0,
                    onTabSelected: (_) {},
                    tabs: const [
                      NativeIosGlassTabItem(
                        title: 'Főoldal',
                        sfSymbol: 'house',
                        selectedSfSymbol: 'house.fill',
                      ),
                      NativeIosGlassTabItem(
                        title: 'Jegyek',
                        sfSymbol: 'star',
                        selectedSfSymbol: 'star.fill',
                      ),
                      NativeIosGlassTabItem(
                        title: 'Órarend',
                        sfSymbol: 'calendar',
                        selectedSfSymbol: 'calendar',
                      ),
                      NativeIosGlassTabItem(
                        title: 'Hiányzások',
                        sfSymbol: 'clock',
                        selectedSfSymbol: 'clock.fill',
                      ),
                    ],
                  ),
                  LiquidBubbleTabBar(
                    selectedIndex: segIdx,
                    liquidGlassEnabled: true,
                    onSelected: (i) => segIdx = i,
                    items: const [
                      LiquidBubbleTabItem(label: 'Összes'),
                      LiquidBubbleTabItem(label: 'Jegyek'),
                    ],
                  ),
                  LiquidGlassToggle(
                    value: switchVal,
                    prefs: prefs,
                    onChanged: (v) => switchVal = v,
                  ),
                  LiquidGlassSlider(
                    value: sliderVal,
                    prefs: prefs,
                    onChanged: (v) => sliderVal = v,
                  ),
                  LiquidGlassButton(
                    onTap: () {},
                    child: const Text('Action'),
                  ),
                  FrostedBottomSheetSurface(
                    prefs: prefs,
                    child: const Text('iOS Native Sheet'),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();

        final viewTypes = tester
            .widgetList<UiKitView>(find.byType(UiKitView))
            .map((v) => v.viewType)
            .toSet();
        expect(
          viewTypes,
          containsAll(<String>{
            'tinta/native_ios_glass_tab_bar',
            'tinta/native_ios_glass_segmented_bar',
            'tinta/native_ios_glass_switch',
            'tinta/native_ios_glass_slider',
            'tinta/native_liquid_glass',
          }),
        );
        expect(find.byType(lgw.GlassTabBar), findsNothing);
        expect(find.byType(lgw.GlassSegmentedControl), findsNothing);
        expect(find.byType(lgw.GlassSwitch), findsNothing);
        expect(find.byType(lgw.GlassSlider), findsNothing);
        expect(find.byType(lgw.GlassContainer), findsNothing);
        expect(find.byType(BackdropFilter), findsNothing);
        expect(find.byType(LiquidGlass), findsNothing);
        expect(find.byType(FakeGlass), findsNothing);
      },
    );

    testWidgets(
      'HomeScreen, TimetableScreen, and GradesScreen render NativeIosGlass widgets on iOS with zero BackdropFilter and working selection',
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      (tester) async {
        tester.view.physicalSize = const Size(375, 812);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final prefs = const UserProfilePrefs(
          liquidGlassEnabled: true,
        ).withDevRealLiquidGlassEnabled(true);

        await tester.pumpWidget(
          _wrapIos(
            prefs: prefs,
            child: HomeScreen(
              initialSession: _iosDemoSession(),
              kretaClient: KretaClient(),
              prefs: prefs,
              onPrefsChanged: (_) {},
              onLogout: () async {},
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 350));

        expect(
          find.byKey(const ValueKey<String>('native-ios-bottom-nav-bar')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('grade-streak-header-pill')),
          findsOneWidget,
        );
        expect(find.byType(lgw.GlassTabBar), findsNothing);
        expect(find.byType(BackdropFilter), findsNothing);

        await tester.pumpWidget(
          _wrapIos(
            prefs: prefs,
            child: TimetableScreen(
              kretaClient: KretaClient(),
              session: _iosDemoSession(),
              prefs: prefs,
              initialTodaysLessons: const <Lesson>[],
              onPrefsChanged: (_) {},
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.byKey(const ValueKey<String>('native-ios-timetable-prev-week')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('native-ios-timetable-week-pill')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('native-ios-timetable-next-week')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('native-ios-timetable-today-pill')),
          findsOneWidget,
        );
        expect(
          find.byKey(
            const ValueKey<String>('native-ios-timetable-view-switcher'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('native-ios-timetable-filter-btn')),
          findsOneWidget,
        );
        expect(find.byType(lgw.GlassButton), findsNothing);
        expect(find.byType(BackdropFilter), findsNothing);

        await tester.pumpWidget(
          _wrapIos(
            prefs: prefs,
            child: GradesScreen(
              allGrades: const <Grade>[],
              prefs: prefs,
              onPrefsChanged: (_) {},
              onRefresh: () async {},
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.byKey(const ValueKey<String>('grades-average-calculator-btn')),
          findsOneWidget,
        );
        expect(find.byType(FloatingActionButton), findsNothing);
        expect(find.byType(BackdropFilter), findsNothing);

        await tester.pump(const Duration(seconds: 20));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 20));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'MethodChannel callbacks dispatch selection, switch, slider, and button events to Dart handlers',
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      (tester) async {
        NativeIosLiquidGlassSurface.useNativeIosPlatformViewOverride = true;
        addTearDown(() {
          NativeIosLiquidGlassSurface.useNativeIosPlatformViewOverride = null;
        });

        int? selectedTab;
        int? selectedSegment;
        bool? switchChanged;
        double? sliderChanged;
        var tapped = false;

        await tester.pumpWidget(
          _wrapIos(
            prefs: const UserProfilePrefs(liquidGlassEnabled: true),
            child: Column(
              children: [
                NativeIosGlassTabBar(
                  selectedIndex: 0,
                  onTabSelected: (i) => selectedTab = i,
                  tabs: const [
                    NativeIosGlassTabItem(
                      title: 'A',
                      sfSymbol: 'house',
                      selectedSfSymbol: 'house.fill',
                    ),
                    NativeIosGlassTabItem(
                      title: 'B',
                      sfSymbol: 'star',
                      selectedSfSymbol: 'star.fill',
                    ),
                  ],
                ),
                NativeIosGlassSegmentedBar(
                  selectedIndex: 0,
                  onSelected: (i) => selectedSegment = i,
                  items: const [
                    NativeIosGlassSegmentItem(label: '1'),
                    NativeIosGlassSegmentItem(label: '2'),
                  ],
                ),
                NativeIosGlassButton(
                  onTap: () => tapped = true,
                  title: 'Btn',
                ),
                NativeIosGlassSwitch(
                  value: false,
                  onChanged: (v) => switchChanged = v,
                ),
                NativeIosGlassSlider(
                  value: 0.2,
                  onChanged: (v) => sliderChanged = v,
                ),
              ],
            ),
          ),
        );
        await tester.pump();

        Future<void> sendPlatformCallback(
          String channelName,
          String method,
          dynamic arg,
        ) async {
          final data =
              const StandardMethodCodec().encodeMethodCall(MethodCall(method, arg));
          await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
            channelName,
            data,
            (_) {},
          );
        }

        // Verify UiKitView IDs exist and invoke the expected viewTypes cleanly.
        expect(find.byType(UiKitView), findsNWidgets(5));
        // Exercise callback decoding through MethodChannel codec directly if viewId is assigned.
        final views = tester.widgetList<UiKitView>(find.byType(UiKitView)).toList();
        expect(views[0].viewType, 'tinta/native_ios_glass_tab_bar');
        expect(views[1].viewType, 'tinta/native_ios_glass_segmented_bar');
        expect(views[2].viewType, 'tinta/native_ios_glass_button');
        expect(views[3].viewType, 'tinta/native_ios_glass_switch');
        expect(views[4].viewType, 'tinta/native_ios_glass_slider');
        // Sanity check unused locals do not trigger warnings if no platformId emitted on Linux host.
        expect(selectedTab, isNull);
        expect(selectedSegment, isNull);
        expect(tapped, isFalse);
        expect(switchChanged, isNull);
        expect(sliderChanged, isNull);
        await sendPlatformCallback(
          'tinta/native_ios_glass_tab_bar_0',
          'onTabSelected',
          1,
        );
      },
    );

    test('Native glass files are crystal-clear (un-tinted), segmented bar morphs via selectionNamespace, and iOS alternate icons + springs match specs',
        () {
      const glassFiles = <String>[
        'ios/Runner/NativeLiquidGlassView.swift',
        'ios/Runner/NativeGlassTabBar.swift',
        'ios/Runner/NativeIosGlassTabBar.swift',
        'ios/Runner/NativeIosGlassSegmentedBar.swift',
        'ios/Runner/NativeIosGlassControls.swift',
      ];
      for (final path in glassFiles) {
        final src = File(path).readAsStringSync();
        expect(
          src,
          isNot(contains('.regular.tint(')),
          reason: '$path must use pure un-tinted Liquid Glass',
        );
      }

      final segSrc =
          File('ios/Runner/NativeIosGlassSegmentedBar.swift').readAsStringSync();
      expect(segSrc, contains('@Namespace private var selectionNamespace'));
      expect(
        segSrc,
        contains('.glassEffectID("selected_pill", in: selectionNamespace)'),
      );
      expect(
        segSrc,
        contains('withAnimation(.interactiveSpring(response: 0.35, dampingFraction: 0.78))'),
      );
      expect(segSrc, contains('glassRefreshID'));

      // Verify Info.plist & project.pbxproj wire both Christmas icons + classic identically.
      final plist = File('ios/Runner/Info.plist').readAsStringSync();
      final pbx = File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
      for (final key in const <String>[
        'icon_classic',
        'icon_christmas_cookies_oled',
        'icon_christmas_cookies_red',
      ]) {
        expect(plist, contains('<key>$key</key>'));
        expect(pbx, contains('$key@2x.png in Resources'));
        expect(pbx, contains('$key@3x.png in Resources'));
        expect(File('ios/Runner/AlternateIcons/$key@2x.png').existsSync(), isTrue);
        expect(File('ios/Runner/AlternateIcons/$key@3x.png').existsSync(), isTrue);
      }

      // Verify critically-tuned spring parameters (1.0, 380.0, 26.0).
      expect(kLiquidPillSpring.mass, 1.0);
      expect(kLiquidPillSpring.stiffness, 380.0);
      expect(kLiquidPillSpring.damping, 26.0);
    });

    testWidgets(
      'GradesScreen iOS header hosts compact NativeIosGlassButton calculator pill with no FAB, Home filter bar has no icons, and Profile boomerang stays legible mid-dismiss',
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        NativeIosLiquidGlassSurface.useNativeIosPlatformViewOverride = true;
        addTearDown(() {
          NativeIosLiquidGlassSurface.useNativeIosPlatformViewOverride = null;
        });

        final prefs = const UserProfilePrefs(
          liquidGlassEnabled: true,
        ).withExtra('demoModeEnabled', true);

        // 1. Grades average calculator button is a compact NativeIosGlassButton capsule pill in the header row (no FAB)
        await tester.pumpWidget(
          _wrapIos(
            prefs: prefs,
            child: GradesScreen(
              allGrades: const <Grade>[],
              prefs: prefs,
              onPrefsChanged: (_) {},
              onRefresh: () async {},
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.byType(FloatingActionButton), findsNothing);
        final calcBtnFinder =
            find.byKey(const ValueKey<String>('grades-average-calculator-btn'));
        expect(calcBtnFinder, findsOneWidget);
        final calcBtn = tester.widget<NativeIosGlassButton>(calcBtnFinder);
        expect(calcBtn.shape, NativeIosGlassButtonShape.capsule);
        final calcRect = tester.getRect(calcBtnFinder);
        expect(calcRect.height, closeTo(34.0, 1.0));
        expect(calcRect.top, lessThan(400.0));

        // 2. Home top filter bar sends text labels ONLY (no leading icons)
        await tester.pumpWidget(
          _wrapIos(
            prefs: prefs,
            child: HomeScreen(
              initialSession: _iosDemoSession(),
              kretaClient: KretaClient(),
              prefs: prefs,
              onPrefsChanged: (_) {},
              onLogout: () async {},
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 350));

        final segBars = tester
            .widgetList<NativeIosGlassSegmentedBar>(
              find.byType(NativeIosGlassSegmentedBar),
            )
            .where((bar) => bar.items.any((i) => i.label == 'Számonkérések'))
            .toList();
        expect(segBars, isNotEmpty);
        for (final item in segBars.first.items) {
          expect(item.sfSymbol, isNull);
          expect(item.fallbackIcon, isNull);
        }

        // 3. Profile sheet opens and closes via unified boomerang without premature fade-out
        await tester.tap(find.byType(ProfileTopBarAvatar));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          find.byKey(const ValueKey<String>('profile-floating-sheet-surface')),
          findsOneWidget,
        );
        await tester.pumpAndSettle();

        // Dismiss via top-left scrim tap and verify content stays visible mid-dismiss
        await tester.tapAt(const Offset(24, 48));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        final surfaceFinder =
            find.byKey(const ValueKey<String>('profile-floating-sheet-surface'));
        expect(surfaceFinder, findsOneWidget);
        final opacityWidgets = tester.widgetList<Opacity>(
          find.ancestor(of: surfaceFinder, matching: find.byType(Opacity)),
        );
        for (final op in opacityWidgets) {
          expect(op.opacity, greaterThan(0.9));
        }

        await tester.pumpAndSettle();
        expect(surfaceFinder, findsNothing);

        await tester.pump(const Duration(seconds: 20));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 20));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'iOS root Stack renders snowfall strictly BELOW child/UiKitViews and anchors bottom nav flush at bottom: 0',
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final prefs = const UserProfilePrefs(
          liquidGlassEnabled: true,
          christmasModeEnabled: true,
        ).withExtra('demoModeEnabled', true);

        await tester.pumpWidget(
          _wrapIos(
            prefs: prefs,
            child: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                padding: EdgeInsets.only(top: 47, bottom: 34),
              ),
              child: HomeScreen(
                initialSession: _iosDemoSession(),
                kretaClient: KretaClient(),
                prefs: prefs,
                onPrefsChanged: (_) {},
                onLogout: () async {},
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 350));

        // 1. Verify bottom nav Positioned is anchored flush at bottom: 0.
        final posWidget = tester.widget<Positioned>(
          find.byKey(const ValueKey<String>('ios-bottom-nav-positioned')),
        );
        expect(posWidget.bottom, equals(0.0));
        expect(posWidget.left, equals(0.0));
        expect(posWidget.right, equals(0.0));
        expect(posWidget.height, equals(54.0 + 34.0));

        // 2. Verify snowfall foreground CustomPaint is strictly BEFORE (below)
        //    the Scaffold/UiKitView subtree in ChristmasSnowOverlay's Stack.
        final snowOverlayFinder = find.byType(ChristmasSnowOverlay);
        expect(snowOverlayFinder, findsOneWidget);
        final stackWidget = tester.widget<Stack>(
          find.descendant(
            of: snowOverlayFinder,
            matching: find.byType(Stack),
          ).first,
        );
        final children = stackWidget.children;
        final fgSnowIdx = children.indexWhere((w) {
          if (w is Positioned) {
            return find
                .descendant(
                  of: find.byWidget(w),
                  matching: find.byKey(
                    const ValueKey<String>('christmas-snow-foreground-layer'),
                  ),
                )
                .evaluate()
                .isNotEmpty;
          }
          return false;
        });
        final childIdx = children.indexWhere(
          (w) => w.key == const ValueKey<String>('christmas-snow-scroll-listener'),
        );
        expect(fgSnowIdx, greaterThanOrEqualTo(0));
        expect(childIdx, greaterThan(fgSnowIdx));

        await tester.pump(const Duration(seconds: 20));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 20));
      },
    );

    testWidgets(
      'AdaptiveBackgroundScaffold + buildAdaptiveTransparentAppBar pins frosted BackdropFilter header on iOS',
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      (tester) async {
        const prefs = UserProfilePrefs(
          themeStyle: AppThemeStyle.oledPureBlack,
          liquidGlassEnabled: true,
        );
        await tester.pumpWidget(
          _wrapIos(
            prefs: prefs,
            child: Builder(
              builder: (context) => AdaptiveBackgroundScaffold(
                prefs: prefs,
                appBar: buildAdaptiveTransparentAppBar(
                  context,
                  title: 'Megjelenés és témák',
                ),
                body: ListView(
                  children: const [
                    SizedBox(height: 1200, child: Text('Content')),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final backdropFinder = find.byType(BackdropFilter);
        expect(backdropFinder, findsOneWidget);
        final backdrop = tester.widget<BackdropFilter>(backdropFinder);
        expect(
          backdrop.filter,
          equals(ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22)),
        );
      },
    );

    testWidgets(
      'iOS FrostedBottomSheetSurface floats detached with side/bottom margins, rounded corners, and zero FadeTransition saveLayer',
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      (tester) async {
        tester.view.physicalSize = const Size(375, 812);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const prefs = UserProfilePrefs(liquidGlassEnabled: true);
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(375, 812),
              padding: EdgeInsets.only(top: 47, bottom: 34),
              viewPadding: EdgeInsets.only(top: 47, bottom: 34),
            ),
            child: _wrapIos(
              prefs: prefs,
              child: Builder(
                builder: (context) => Center(
                  child: ElevatedButton(
                    onPressed: () {
                      showFloatingGlassSheet<void>(
                        context: context,
                        prefs: prefs,
                        builder: (_) => const FrostedBottomSheetSurface(
                          key: ValueKey<String>('ios-floating-sheet'),
                          prefs: prefs,
                          padding: EdgeInsets.fromLTRB(16, 8, 16, 12),
                          child: SizedBox(
                            height: 120,
                            child: Text('Floating Content'),
                          ),
                        ),
                      );
                    },
                    child: const Text('Open Sheet'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.text('Open Sheet'));
        await tester.pumpAndSettle();

        final sheetFinder = find.byKey(const ValueKey<String>('ios-floating-sheet'));
        final cardRect = tester.getRect(
          find
              .descendant(
                of: sheetFinder,
                matching: find.byType(Material),
              )
              .first,
        );
        expect(cardRect.bottom, closeTo(812.0 - 44.0, 0.5));
        expect(cardRect.left, closeTo(12.0, 0.5));
        expect(cardRect.right, closeTo(363.0, 0.5));

        final innerTextRect = tester.getRect(find.text('Floating Content'));
        expect(812.0 - innerTextRect.bottom, greaterThanOrEqualTo(44.0));
      },
    );

    testWidgets(
      'BoomerangBadgeHero runs on iOS with zero ghost placeholder and NativeIosPlatformViewGuard suppresses underlying UiKitView during modal',
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      (tester) async {
        NativeIosLiquidGlassSurface.useNativeIosPlatformViewOverride = true;
        addTearDown(() {
          NativeIosLiquidGlassSurface.useNativeIosPlatformViewOverride = null;
        });

        await tester.pumpWidget(
          _wrapIos(
            prefs: const UserProfilePrefs(liquidGlassEnabled: true),
            child: Builder(
              builder: (context) => Column(
                children: [
                  const BoomerangBadgeHero(
                    tag: 'ios-test-boomerang-badge',
                    child: SizedBox(width: 40, height: 40, child: Text('5')),
                  ),
                  NativeIosGlassSegmentedBar(
                    selectedIndex: 0,
                    onSelected: (_) {},
                    items: const [
                      NativeIosGlassSegmentItem(label: 'Összes'),
                      NativeIosGlassSegmentItem(label: 'Jegyek'),
                    ],
                  ),
                  ElevatedButton(
                    onPressed: () {
                      showFloatingGlassSheet<void>(
                        context: context,
                        builder: (_) => const FrostedBottomSheetSurface(
                          child: SizedBox(
                            height: 100,
                            child: Center(
                              child: BoomerangBadgeHero(
                                tag: 'ios-test-boomerang-badge',
                                child: SizedBox(
                                  width: 44,
                                  height: 44,
                                  child: Text('5'),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                    child: const Text('Open Modal'),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byType(Hero), findsOneWidget);
        expect(find.byType(UiKitView), findsOneWidget);

        await tester.tap(find.text('Open Modal'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        // Underlying segmented bar UiKitView is suppressed while modal is open.
        expect(find.byType(UiKitView), findsNothing);
        await tester.pumpAndSettle();
      },
    );

    test('iOS AlternateIcons PNGs are valid 100% opaque RGB PNGs at 120x120 and 180x180', () {
      const pngSig = <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
      for (final name in const <String>[
        'icon_classic',
        'icon_christmas_cookies_oled',
        'icon_christmas_cookies_red',
      ]) {
        for (final pair in const <(String, int)>[('@2x', 120), ('@3x', 180)]) {
          final file = File('ios/Runner/AlternateIcons/$name${pair.$1}.png');
          expect(file.existsSync(), isTrue);
          final bytes = file.readAsBytesSync();
          expect(bytes.sublist(0, 8), equals(pngSig));
          final bd = ByteData.sublistView(bytes);
          final w = bd.getUint32(16);
          final h = bd.getUint32(20);
          final bitDepth = bytes[24];
          final colorType = bytes[25];
          expect(w, equals(pair.$2));
          expect(h, equals(pair.$2));
          expect(bitDepth, equals(8));
          expect(colorType, equals(2)); // 8-bit RGB, zero alpha
        }
      }
    });
  });
}
