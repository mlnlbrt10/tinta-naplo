import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lgw;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tinta_naplo/providers/app_providers.dart';
import 'package:tinta_naplo/screens/grades_screen.dart';
import 'package:tinta_naplo/screens/home_screen.dart';
import 'package:tinta_naplo/screens/more_screen.dart';
import 'package:tinta_naplo/screens/timetable_screen.dart';
import 'package:tinta_naplo/services/kreta_client.dart';
import 'package:tinta_naplo/services/token_storage_service.dart';
import 'package:tinta_naplo/theme/oled_theme.dart';
import 'package:tinta_naplo/widgets/animation_helpers.dart';
import 'package:tinta_naplo/widgets/christmas_snowfall_overlay.dart';
import 'package:tinta_naplo/widgets/expandable_profile_card.dart';
import 'package:tinta_naplo/widgets/frosted_inspection_modal.dart';
import 'package:tinta_naplo/widgets/glass_card.dart';
import 'package:tinta_naplo/widgets/real_liquid_glass.dart';
import 'package:tinta_naplo/widgets/tinta_liquid_glass.dart';

Widget _wrapWithProviders({
  required UserProfilePrefs prefs,
  required Widget child,
  ThemeMode themeMode = ThemeMode.dark,
}) {
  UserProfilePrefs.syncActiveGlobals(prefs);
  final settings = SettingsProvider(initialPrefs: prefs);
  final theme = ThemeProvider(settings);
  final commute = CommuteProvider(settings);
  return AppProvidersScope(
    settings: settings,
    theme: theme,
    commute: commute,
    child: lgw.LiquidGlassWidgets.wrap(
      brightnessResolver: Theme.maybeBrightnessOf,
      child: MaterialApp(
        themeMode: themeMode,
        theme: ThemeData.light(),
        darkTheme: OledTheme.buildTheme(prefs: prefs),
        home: Scaffold(body: child),
      ),
    ),
  );
}

StoredSession _demoSession() => StoredSession(
      accessToken: 'demo_token',
      refreshToken: 'demo_refresh',
      idToken: 'demo_id_token',
      instituteCode: 'demo',
      userName: 'demo_user',
      expiresAt: DateTime.now().add(const Duration(hours: 1)),
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    TintaLiquidGlassManager.resetForTesting();
    TintaLiquidGlassManager.isShaderFilterSupportedOverride = false;
    UserProfilePrefs.syncActiveGlobals(const UserProfilePrefs());
  });

  group('Setup & Impeller Configuration', () {
    test('pubspec.yaml declares liquid_glass_widgets ^1.25.0', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('liquid_glass_widgets: ^1.25.0'));
    });

    test('lib/main.dart initializes LiquidGlassWidgets and wraps app', () {
      final mainDart = File('lib/main.dart').readAsStringSync();
      expect(mainDart, contains('LiquidGlassWidgets.initialize()'));
      expect(mainDart, contains('LiquidGlassWidgets.wrap('));
      expect(mainDart, contains('RealLiquidGlassTheme.themeData'));
    });

    test('ios/Runner/Info.plist enables FLTEnableImpeller & embedded views',
        () {
      final plist = File('ios/Runner/Info.plist').readAsStringSync();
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

    test(
        'RealLiquidGlassTheme optics provide strong edge refraction on flagships and reduce blur overhead on balanced GPUs',
        () {
      expect(
        RealLiquidGlassTheme.resolveQuality(),
        equals(lgw.GlassQuality.premium),
      );
      expect(RealLiquidGlassTheme.tabBarLensOptics.enabled, isFalse);
      expect(RealLiquidGlassTheme.segmentedLensOptics.enabled, isFalse);
      expect(
        RealLiquidGlassTheme.tabMagnification,
        inInclusiveRange(1.10, 1.16),
      );
      expect(
        RealLiquidGlassTheme.segmentedMagnification,
        inInclusiveRange(1.08, 1.13),
      );
      expect(
        RealLiquidGlassTheme.indicatorPinchStrength,
        inInclusiveRange(0.26, 0.38),
      );
      expect(RealLiquidGlassTheme.buttonStretch, closeTo(0.30, 0.001));
      expect(
        RealLiquidGlassTheme.buttonInteractionScale,
        closeTo(1.05, 0.001),
      );

      // Hardware tier classifier: S24 Ultra -> high, Honor Magic 8 Lite -> balanced.
      expect(
        RealLiquidGlassTheme.classifyAndroidHardware(
          socModel: 'SM8650',
          model: 'SM-S928B',
          manufacturer: 'samsung',
        ),
        equals(GlassPerformanceTier.high),
      );
      expect(
        RealLiquidGlassTheme.classifyAndroidHardware(
          socModel: 'SM6450',
          model: 'BRP-NX1 Magic 8 Lite',
          manufacturer: 'HONOR',
        ),
        equals(GlassPerformanceTier.balanced),
      );

      for (final brightness in Brightness.values) {
        final track = RealLiquidGlassTheme.trackSettings(brightness: brightness);
        final indicator =
            RealLiquidGlassTheme.indicatorSettings(brightness: brightness);
        final topControl =
            RealLiquidGlassTheme.topControlSettings(brightness: brightness);
        expect(track.thickness, inInclusiveRange(20.0, 26.0));
        expect(indicator.thickness, inInclusiveRange(20.0, 26.0));
        expect(topControl.thickness, inInclusiveRange(20.0, 26.0));
        expect(track.refractiveIndex, inInclusiveRange(1.30, 1.42));
        expect(indicator.refractiveIndex, inInclusiveRange(1.30, 1.42));
        expect(topControl.refractiveIndex, inInclusiveRange(1.30, 1.42));
        expect(track.chromaticAberration, inInclusiveRange(0.40, 0.56));
        expect(indicator.chromaticAberration, inInclusiveRange(0.40, 0.56));
        expect(track.lightIntensity, inInclusiveRange(1.75, 2.00));
        expect(indicator.lightIntensity, inInclusiveRange(1.75, 2.00));
        expect(
          track.lightAngle,
          closeTo(RealLiquidGlassTheme.specularLightAngle, 0.001),
        );
        expect(track.ambientStrength, closeTo(0.48, 0.001));
        expect(indicator.ambientStrength, closeTo(0.48, 0.001));
        expect(track.blur, inInclusiveRange(0.5, 1.0));
        expect(topControl.blur, inInclusiveRange(0.5, 1.0));
        expect(indicator.blur, equals(0.0));
        expect(track.rimLight, greaterThanOrEqualTo(0.60));
        expect(track.ambientRim, greaterThanOrEqualTo(0.36));
        expect(indicator.ambientRim, greaterThanOrEqualTo(0.38));

        // Crystal-clear dark glass tint with visible capsule fill on top controls.
        if (brightness == Brightness.dark) {
          expect(track.glassColor.a, inInclusiveRange(0.055, 0.075));
          expect(indicator.glassColor.a, inInclusiveRange(0.055, 0.075));
          expect(topControl.glassColor.a, inInclusiveRange(0.075, 0.09));
        }
        final opaqueTinted = RealLiquidGlassTheme.trackSettings(
          brightness: brightness,
          tintColor: const Color(0xFFFF0000),
        );
        expect(opaqueTinted.glassColor.a, lessThanOrEqualTo(0.16));

        // Indicator droplet is never solid black (#000000) and never alpha 0.
        final resting = RealLiquidGlassTheme.restingIndicatorColor(brightness);
        expect(resting.a, greaterThan(0.05));
        expect(resting.toARGB32() & 0x00FFFFFF, isNot(equals(0x000000)));
        expect(indicator.glassColor.a, greaterThan(0.04));
      }

      // Balanced GPU tier drops multi-tap blur & uses single-pass standard shader.
      RealLiquidGlassTheme.setPerformanceTierForTesting(
        GlassPerformanceTier.balanced,
      );
      expect(
        RealLiquidGlassTheme.resolveQuality(),
        equals(lgw.GlassQuality.standard),
      );
      expect(RealLiquidGlassTheme.resolveInnerBlur(), equals(0.0));
      expect(RealLiquidGlassTheme.resolveEnableBlend(), isFalse);
      expect(
        RealLiquidGlassTheme.trackSettings(brightness: Brightness.dark).blur,
        equals(0.0),
      );
      RealLiquidGlassTheme.resetPerformanceTierForTesting();
    });
  });

  group('Scope Isolation: Default Liquid Glass Untouched When Toggle OFF', () {
    testWidgets(
      'Standard controls and segmented bars do not mount liquid_glass_widgets when devRealLiquidGlassEnabled is false',
      (tester) async {
        final prefs = const UserProfilePrefs(
          liquidGlassEnabled: true,
        ).withDevRealLiquidGlassEnabled(false);

        await tester.pumpWidget(
          _wrapWithProviders(
            prefs: prefs,
            child: Column(
              children: [
                LiquidBubbleTabBar(
                  selectedIndex: 0,
                  liquidGlassEnabled: true,
                  onSelected: (_) {},
                  items: const [
                    LiquidBubbleTabItem(label: 'Összes'),
                    LiquidBubbleTabItem(label: 'Jegyek'),
                    LiquidBubbleTabItem(label: 'Házik'),
                    LiquidBubbleTabItem(label: 'Számonkérések'),
                  ],
                ),
                LiquidGlassToggle(
                  value: true,
                  prefs: prefs,
                  onChanged: (_) {},
                ),
                LiquidGlassSlider(
                  value: 0.5,
                  prefs: prefs,
                  onChanged: (_) {},
                ),
                FrostedBottomSheetSurface(
                  prefs: prefs,
                  child: const Text('Default Sheet'),
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(lgw.GlassSegmentedControl), findsNothing);
        expect(find.byType(lgw.GlassTabBar), findsNothing);
        expect(find.byType(lgw.GlassSwitch), findsNothing);
        expect(find.byType(lgw.GlassSlider), findsNothing);
        expect(find.byType(lgw.GlassContainer), findsNothing);
      },
    );

    testWidgets(
      'Default Liquid Glass HomeScreen keeps VerticalScrollEdgeFades bottomFadeHeight untouched when devRealLiquidGlassEnabled is false',
      (tester) async {
        final prefs = const UserProfilePrefs(
          liquidGlassEnabled: true,
        ).withDevRealLiquidGlassEnabled(false);

        await tester.pumpWidget(
          _wrapWithProviders(
            prefs: prefs,
            child: HomeScreen(
              initialSession: _demoSession(),
              kretaClient: KretaClient(),
              prefs: prefs,
              onPrefsChanged: (_) {},
              onLogout: () async {},
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 350));

        final homeEdgeFades = tester.widget<VerticalScrollEdgeFades>(
          find.descendant(
            of: find.byType(HomeScreen),
            matching: find.byType(VerticalScrollEdgeFades),
          ),
        );
        expect(homeEdgeFades.bottomFadeHeight, greaterThan(0.0));
        expect(
          find.byKey(const ValueKey<String>('real-glass-bottom-nav-bar')),
          findsNothing,
        );

        await tester.pump(const Duration(seconds: 20));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 20));
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Real Liquid Glass ON: Controls, Bars, Gestures & Impeller Rules', () {
    testWidgets(
      'Home/Grades/Absences borderless lens bars use non-scrolling transparent GlassSegmentedControl',
      (tester) async {
        final prefs = const UserProfilePrefs(
          liquidGlassEnabled: true,
        ).withDevRealLiquidGlassEnabled(true);

        int selected = 0;
        await tester.pumpWidget(
          _wrapWithProviders(
            prefs: prefs,
            child: SizedBox(
              width: 360,
              child: Column(
                children: [
                  LiquidBubbleTabBar(
                    selectedIndex: selected,
                    liquidGlassEnabled: true,
                    realGlassStyle: RealGlassBarStyle.borderlessLens,
                    realGlassSegmentHorizontalPadding: 5.0,
                    onSelected: (i) => selected = i,
                    items: const [
                      LiquidBubbleTabItem(label: 'Összes'),
                      LiquidBubbleTabItem(label: 'Jegyek'),
                      LiquidBubbleTabItem(label: 'Házik'),
                      LiquidBubbleTabItem(label: 'Számonkérések'),
                    ],
                  ),
                  const SizedBox(height: 12),
                  LiquidBubbleTabBar(
                    selectedIndex: 0,
                    liquidGlassEnabled: true,
                    realGlassStyle: RealGlassBarStyle.borderlessLens,
                    realGlassSegmentHorizontalPadding: 8.0,
                    onSelected: (_) {},
                    items: const [
                      LiquidBubbleTabItem(label: 'A-Z'),
                      LiquidBubbleTabItem(label: 'Átlag ↑ (Javítandó)'),
                      LiquidBubbleTabItem(label: 'Átlag ↓ (Legjobb)'),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('real-glass-segmented-capsule-track')),
          findsNWidgets(2),
        );
        for (final trackBox in tester.widgetList<DecoratedBox>(
          find.byKey(
            const ValueKey<String>('real-glass-segmented-capsule-track'),
          ),
        )) {
          final deco = trackBox.decoration as BoxDecoration;
          expect(deco.color!.a, closeTo(0.06, 0.005));
          final border = deco.border! as Border;
          expect(border.top.width, equals(1.0));
          expect(border.top.color.a, closeTo(0.12, 0.005));
        }
        final segFinder = find.byType(lgw.GlassSegmentedControl);
        expect(segFinder, findsNWidgets(2));
        for (final seg
            in tester.widgetList<lgw.GlassSegmentedControl>(segFinder)) {
          expect(seg.isScrollable, isFalse);
          expect(seg.backgroundColor, equals(Colors.transparent));
          expect(seg.quality, equals(lgw.GlassQuality.premium));
          expect(seg.useOwnLayer, isFalse);
          expect(seg.settings?.thickness, inInclusiveRange(20.0, 26.0));
          expect(seg.settings?.blur, inInclusiveRange(0.5, 1.0));
        }
        expect(
          find.byKey(const ValueKey<String>('real-glass-segmented-resting-lens')),
          findsNWidgets(2),
        );
        // No SingleChildScrollView wrapping the filter bar.
        expect(find.byType(SingleChildScrollView), findsNothing);
        expect(find.text('Számonkérések'), findsOneWidget);
        expect(find.text('Átlag ↑ (Javítandó)'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Timetable weekday selector uses frosted-glass capsule track (GlassTabBar.inline)',
      (tester) async {
        final prefs = const UserProfilePrefs(
          liquidGlassEnabled: true,
        ).withDevRealLiquidGlassEnabled(true);

        await tester.pumpWidget(
          _wrapWithProviders(
            prefs: prefs,
            child: SizedBox(
              width: 360,
              child: LiquidBubbleTabBar(
                selectedIndex: 2,
                liquidGlassEnabled: true,
                realGlassStyle: RealGlassBarStyle.frostedCapsuleTrack,
                onSelected: (_) {},
                items: const [
                  LiquidBubbleTabItem(label: 'H'),
                  LiquidBubbleTabItem(label: 'K'),
                  LiquidBubbleTabItem(label: 'Sze'),
                  LiquidBubbleTabItem(label: 'Cs'),
                  LiquidBubbleTabItem(label: 'P'),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final inlineFinder =
            find.byKey(const ValueKey<String>('real-glass-inline-capsule-bar'));
        expect(inlineFinder, findsOneWidget);
        final bar = tester.widget<lgw.GlassTabBar>(inlineFinder);
        expect(bar.quality, equals(lgw.GlassQuality.premium));
        expect(bar.backgroundQuality, equals(lgw.GlassQuality.premium));
        expect(bar.enableBlend, isTrue);
        expect(bar.innerBlur, inInclusiveRange(0.5, 1.0));
        expect(bar.settings, isNotNull);
        expect(bar.settings!.thickness, inInclusiveRange(20.0, 26.0));
        expect(bar.settings!.refractiveIndex, inInclusiveRange(1.30, 1.42));
        expect(bar.settings!.blur, inInclusiveRange(0.5, 1.0));
        expect(bar.settings!.glassColor.a, greaterThan(0.05));
        expect(
          find.byKey(const ValueKey<String>('real-glass-inline-resting-lens')),
          findsOneWidget,
        );
        expect(find.text('Sze'), findsAtLeastNWidgets(1));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'TimetableScreen top action row mounts AdaptiveLiquidGlassLayer & GlassButtons when Real Liquid Glass is ON',
      (tester) async {
        final prefs = const UserProfilePrefs(
          liquidGlassEnabled: true,
        ).withDevRealLiquidGlassEnabled(true);

        await tester.pumpWidget(
          _wrapWithProviders(
            prefs: prefs,
            child: TimetableScreen(
              kretaClient: KretaClient(),
              session: _demoSession(),
              prefs: prefs,
              initialTodaysLessons: const <Lesson>[],
              onPrefsChanged: (_) {},
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.byKey(const ValueKey<String>('real-glass-timetable-top-layer')),
          findsOneWidget,
        );
        expect(
          find.byType(lgw.AdaptiveLiquidGlassLayer),
          findsAtLeastNWidgets(1),
        );
        for (final ovalKey in const [
          'real-glass-timetable-prev-week',
          'real-glass-timetable-next-week',
          'real-glass-timetable-filter-btn',
        ]) {
          final btn = tester.widget<lgw.GlassButton>(
            find.byKey(ValueKey<String>(ovalKey)),
          );
          expect(btn.useOwnLayer, isFalse);
          expect(btn.quality, equals(lgw.GlassQuality.premium));
          expect(btn.shape, isA<lgw.LiquidOval>());
          expect(btn.settings!.glassColor.a, inInclusiveRange(0.075, 0.09));
        }
        for (final pillKey in const [
          'real-glass-timetable-week-pill',
          'real-glass-timetable-today-pill',
        ]) {
          final btn = tester.widget<lgw.GlassButton>(
            find.byKey(ValueKey<String>(pillKey)),
          );
          expect(btn.useOwnLayer, isFalse);
          expect(btn.quality, equals(lgw.GlassQuality.premium));
          expect(btn.shape, isA<lgw.LiquidRoundedSuperellipse>());
        }
        final viewTrack = tester.widget<lgw.GlassContainer>(
          find.byKey(const ValueKey<String>('real-glass-timetable-view-track')),
        );
        expect(viewTrack.useOwnLayer, isFalse);
        expect(viewTrack.quality, equals(lgw.GlassQuality.premium));
        final viewDroplet = tester.widget<lgw.GlassContainer>(
          find.byKey(
            const ValueKey<String>('real-glass-timetable-view-droplet'),
          ),
        );
        expect(viewDroplet.useOwnLayer, isFalse);
        expect(viewDroplet.quality, equals(lgw.GlassQuality.premium));
        expect(viewDroplet.shape, isA<lgw.LiquidOval>());
        expect(
          find.byKey(const ValueKey<String>('timetable-header-scope')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('timetable-weekday-selector-bar')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('timetable-day-pager-boundary')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('real-glass-inline-capsule-bar')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('real-glass-inline-resting-lens')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'HomeScreen bottom GlassTabBar blocks parent PageView horizontal swipe while pointer is inside bar',
      (tester) async {
        final prefs = const UserProfilePrefs(
          liquidGlassEnabled: true,
        )
            .withHorizontalSwipeTarget(HorizontalSwipeTarget.mainTabs)
            .withDevRealLiquidGlassEnabled(true);

        await tester.pumpWidget(
          _wrapWithProviders(
            prefs: prefs,
            child: HomeScreen(
              initialSession: _demoSession(),
              kretaClient: KretaClient(),
              prefs: prefs,
              onPrefsChanged: (_) {},
              onLogout: () async {},
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 350));

        final homeScaffold = tester.widget<Scaffold>(
          find.descendant(
            of: find.byType(HomeScreen),
            matching: find.byType(Scaffold),
          ),
        );
        expect(homeScaffold.extendBody, isTrue);

        final homeEdgeFades = tester.widget<VerticalScrollEdgeFades>(
          find.descendant(
            of: find.byType(HomeScreen),
            matching: find.byType(VerticalScrollEdgeFades),
          ),
        );
        expect(homeEdgeFades.bottomFadeHeight, equals(0.0));

        final navBarFinder =
            find.byKey(const ValueKey<String>('real-glass-bottom-nav-bar'));
        expect(navBarFinder, findsOneWidget);
        final glassBar = tester.widget<lgw.GlassTabBar>(navBarFinder);
        expect(glassBar.quality, equals(lgw.GlassQuality.premium));
        expect(glassBar.backgroundQuality, equals(lgw.GlassQuality.premium));
        expect(glassBar.enableBlend, isTrue);
        expect(glassBar.settings?.thickness, inInclusiveRange(20.0, 26.0));
        expect(glassBar.settings?.refractiveIndex, inInclusiveRange(1.30, 1.42));
        expect(glassBar.settings?.blur, inInclusiveRange(0.5, 1.0));
        expect(glassBar.magnification, inInclusiveRange(1.10, 1.16));
        expect(glassBar.innerBlur, inInclusiveRange(0.5, 1.0));
        expect(glassBar.indicatorPinchStrength, inInclusiveRange(0.26, 0.38));

        final pageViewFinder =
            find.byKey(const ValueKey<String>('main-tabs-pageview'));
        expect(pageViewFinder, findsOneWidget);
        expect(
          tester.widget<PageView>(pageViewFinder).physics,
          isNot(isA<NeverScrollableScrollPhysics>()),
        );

        // Press down inside the bottom bar hit box -> parent PageView locks.
        final center = tester.getCenter(navBarFinder);
        final gesture = await tester.startGesture(center);
        await tester.pump();
        expect(
          tester.widget<PageView>(pageViewFinder).physics,
          isA<NeverScrollableScrollPhysics>(),
        );

        // Drag horizontally inside the bottom bar -> stays locked.
        await gesture.moveBy(const Offset(45, 0));
        await tester.pump();
        expect(
          tester.widget<PageView>(pageViewFinder).physics,
          isA<NeverScrollableScrollPhysics>(),
        );

        // Release pointer -> parent PageView swipe physics restored.
        await gesture.up();
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          tester.widget<PageView>(pageViewFinder).physics,
          isNot(isA<NeverScrollableScrollPhysics>()),
        );
        // Drain HomeScreen's background load timers cleanly in FakeAsync.
        await tester.pump(const Duration(seconds: 20));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 20));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Modals, close buttons, action buttons, avatar, and solid cards follow Impeller rules (zero Opacity/FadeTransition/ClipRRect wrapper on glass)',
      (tester) async {
        final prefs = const UserProfilePrefs(
          liquidGlassEnabled: true,
        ).withDevRealLiquidGlassEnabled(true);

        await tester.pumpWidget(
          _wrapWithProviders(
            prefs: prefs,
            child: Column(
              children: [
                ProfileTopBarAvatar(prefs: prefs, onTap: () {}),
                PopupTopCloseButton(onTap: () {}),
                PopupBottomCloseButton(onTap: () {}),
                RealGlassActionButton(
                  prefs: prefs,
                  onTap: () {},
                  fallback: const Text('Fallback'),
                  child: const Text('Real Action'),
                ),
                FrostedBottomSheetSurface(
                  prefs: prefs,
                  child: const Text('Real Sheet'),
                ),
                SoftGlassCard(
                  key: const ValueKey<String>('solid-oled-card'),
                  prefs: prefs,
                  child: const Text('Solid 120fps Card'),
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        final sheetGlassFinder =
            find.byKey(const ValueKey<String>('real-glass-sheet-surface'));
        expect(sheetGlassFinder, findsOneWidget);
        // Never wrap lgw.GlassContainer sheet surface in Opacity, FadeTransition, or ClipRRect.
        expect(
          find.ancestor(
            of: sheetGlassFinder,
            matching: find.byType(Opacity),
          ),
          findsNothing,
        );
        expect(
          find.ancestor(
            of: sheetGlassFinder,
            matching: find.byType(ClipRRect),
          ),
          findsNothing,
        );
        // Confirm FrostedBottomSheetSurface itself injects zero FadeTransition around GlassContainer.
        expect(
          find.descendant(
            of: find.byType(FrostedBottomSheetSurface),
            matching: find.byType(FadeTransition),
          ),
          findsNothing,
        );

        // 4 GlassButton instances: avatar, top close, bottom close, action button.
        expect(find.byType(lgw.GlassButton), findsNWidgets(4));
        expect(find.text('Real Action'), findsOneWidget);
        expect(find.text('Fallback'), findsNothing);

        // Dense list card uses lightweight translucent frosted glass (never opaque fill) with zero BackdropFilter.
        final translucentFinder = find.descendant(
          of: find.byKey(const ValueKey<String>('solid-oled-card')),
          matching: find.byKey(
            const ValueKey<String>('real-glass-translucent-card'),
          ),
        );
        expect(translucentFinder, findsOneWidget);
        final translucentContainer =
            tester.widget<Container>(translucentFinder);
        final translucentDeco =
            translucentContainer.decoration! as BoxDecoration;
        expect(translucentDeco.color!.a, inInclusiveRange(0.055, 0.085));
        expect(translucentDeco.border, isNotNull);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('solid-oled-card')),
            matching: find.byType(BackdropFilter),
          ),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'RealGlassDialog, RealGlassChip, RealGlassStepperButton, and keyed RealGlassActionButton honor toggle & preserve keys',
      (tester) async {
        final offPrefs = const UserProfilePrefs(
          liquidGlassEnabled: true,
        ).withDevRealLiquidGlassEnabled(false);

        await tester.pumpWidget(
          _wrapWithProviders(
            prefs: offPrefs,
            child: Column(
              children: [
                RealGlassActionButton(
                  buttonKey: const ValueKey<String>('test-keyed-action'),
                  prefs: offPrefs,
                  onTap: () {},
                  fallback: const OutlinedButton(
                    key: ValueKey<String>('test-keyed-action'),
                    onPressed: null,
                    child: Text('Fallback Btn'),
                  ),
                  child: const Text('Real Btn'),
                ),
                RealGlassChip(
                  prefs: offPrefs,
                  label: const Text('Real Chip'),
                  onTap: () {},
                  fallback: const ChoiceChip(
                    label: Text('Fallback Chip'),
                    selected: false,
                  ),
                ),
                RealGlassDialog(
                  prefs: offPrefs,
                  title: const Text('Real Title'),
                  content: const Text('Real Content'),
                  actions: const [],
                  fallback: const AlertDialog(
                    title: Text('Fallback Dialog'),
                  ),
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey<String>('test-keyed-action')),
            findsOneWidget);
        expect(find.text('Fallback Btn'), findsOneWidget);
        expect(find.text('Fallback Chip'), findsOneWidget);
        expect(find.text('Fallback Dialog'), findsOneWidget);
        expect(find.byType(lgw.GlassButton), findsNothing);
        expect(find.byType(lgw.GlassDialog), findsNothing);

        final onPrefs = offPrefs.withDevRealLiquidGlassEnabled(true);
        await tester.pumpWidget(
          _wrapWithProviders(
            prefs: onPrefs,
            child: Column(
              children: [
                RealGlassActionButton(
                  buttonKey: const ValueKey<String>('test-keyed-action'),
                  prefs: onPrefs,
                  onTap: () {},
                  fallback: const OutlinedButton(
                    key: ValueKey<String>('test-keyed-action'),
                    onPressed: null,
                    child: Text('Fallback Btn'),
                  ),
                  child: const Text('Real Btn'),
                ),
                RealGlassChip(
                  prefs: onPrefs,
                  label: const Text('Real Chip'),
                  onTap: () {},
                  fallback: const ChoiceChip(
                    label: Text('Fallback Chip'),
                    selected: false,
                  ),
                ),
                RealGlassStepperButton(
                  prefs: onPrefs,
                  icon: Icons.add_rounded,
                  onTap: () {},
                ),
                RealGlassDialog(
                  prefs: onPrefs,
                  title: const Text('Real Title'),
                  content: const Text('Real Content'),
                  actions: const [],
                  fallback: const AlertDialog(
                    title: Text('Fallback Dialog'),
                  ),
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey<String>('test-keyed-action')),
            findsOneWidget);
        expect(find.text('Real Btn'), findsOneWidget);
        expect(find.text('Real Chip'), findsOneWidget);
        expect(find.text('Real Title'), findsOneWidget);
        expect(find.byType(lgw.GlassButton), findsNWidgets(3));
        expect(
          find.byKey(const ValueKey<String>('real-glass-dialog-surface')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'GradesScreen Overall Átlagszámoló renders GlassSlider, RealGlassChip, and RealGlassActionButton when Real Glass is ON',
      (tester) async {
        final prefs = const UserProfilePrefs(
          liquidGlassEnabled: true,
        ).withDevRealLiquidGlassEnabled(true);
        final iso = DateTime(2026, 11, 20, 10, 0).toUtc().toIso8601String();
        final sampleGrades = <Grade>[
          Grade.fromJson({
            'Uid': 'g1',
            'RogzitesDatuma': iso,
            'KeszitesDatuma': iso,
            'LattamozasDatuma': iso,
            'Tantargy': {
              'Uid': 'sub_math',
              'Nev': 'Matematika',
              'Kategoria': {'Uid': 'c', 'Nev': 'Matematika', 'Leiras': 'Matek'},
              'SortIndex': 1,
            },
            'Tema': 'Dolgozat',
            'Tipus': {'Uid': 'ev', 'Nev': 'Evkozi', 'Leiras': 'Évközi'},
            'Mod': {'Uid': 'm', 'Nev': 'Irasbeli', 'Leiras': 'Írásbeli'},
            'ErtekFajta': {'Uid': 'j', 'Nev': 'Jegy', 'Leiras': 'Jegy'},
            'ErtekeloTanarNeve': 'Dr. Nagy Béla',
            'SzamErtek': 4,
            'SzovegesErtek': '4',
            'SzovegesErtekelesRovidNev': '4',
            'SulySzazalekErteke': 100,
            'SortIndex': 1,
          }),
        ];

        await tester.pumpWidget(
          _wrapWithProviders(
            prefs: prefs,
            child: GradesScreen(
              allGrades: sampleGrades,
              prefs: prefs,
              onPrefsChanged: (_) {},
              onRefresh: () async {},
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));

        await tester.tap(find.byTooltip('Átlagszámoló'));
        await tester.pumpAndSettle();

        expect(find.byType(lgw.GlassSlider), findsAtLeastNWidgets(1));
        expect(find.byType(RealGlassChip), findsAtLeastNWidgets(1));
        expect(find.byType(RealGlassActionButton), findsAtLeastNWidgets(1));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Messages view renders messages-new-message-btn, GlassSegmentedControl, and messages-mark-all-read-btn when Real Glass is ON',
      (tester) async {
        final prefs = const UserProfilePrefs(
          liquidGlassEnabled: true,
        ).withDevRealLiquidGlassEnabled(true);
        final unreadMsg = KretaMessage(
          uid: 'msg-1',
          sender: 'Igazgatóság',
          subject: 'Tájékoztató',
          body: 'Üzenet szövege',
          sentAt: DateTime(2026, 11, 20, 9, 0),
          isRead: false,
          isSent: false,
        );

        await tester.pumpWidget(
          _wrapWithProviders(
            prefs: prefs,
            child: MoreScreen(
              session: _demoSession(),
              student: null,
              kretaClient: KretaClient(),
              prefs: prefs,
              onPrefsChanged: (_) {},
              onLogout: () {},
              messagesOnly: true,
              initialMessages: <KretaMessage>[unreadMsg],
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byKey(const ValueKey<String>('messages-new-message-btn')),
            findsOneWidget);
        expect(find.byKey(const ValueKey<String>('messages-mark-all-read-btn')),
            findsOneWidget);
        expect(find.byType(lgw.GlassSegmentedControl), findsAtLeastNWidgets(1));
        await tester.pump(const Duration(seconds: 20));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 20));
        expect(tester.takeException(), isNull);
      },
    );

    test('No raw Slider() calls remain in lib/screens/', () {
      final screenFiles = Directory('lib/screens')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'));
      final rawSliderRegex = RegExp(r'\bSlider\s*\(');
      for (final file in screenFiles) {
        final content = file.readAsStringSync();
        expect(
          rawSliderRegex.hasMatch(content),
          isFalse,
          reason: '${file.path} should use LiquidGlassSlider instead of raw Slider',
        );
      }
    });
  });
}
