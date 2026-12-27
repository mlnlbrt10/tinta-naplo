import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lgw;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tinta_naplo/providers/app_providers.dart';
import 'package:tinta_naplo/screens/about_app_screen.dart';
import 'package:tinta_naplo/screens/developer_options_screen.dart';
import 'package:tinta_naplo/services/kreta_client.dart';
import 'package:tinta_naplo/services/token_storage_service.dart';
import 'package:tinta_naplo/theme/oled_theme.dart';
import 'package:tinta_naplo/widgets/animation_helpers.dart';
import 'package:tinta_naplo/widgets/expandable_profile_card.dart';
import 'package:tinta_naplo/widgets/frosted_inspection_modal.dart';
import 'package:tinta_naplo/widgets/glass_card.dart';
import 'package:tinta_naplo/widgets/subject_icon.dart';
import 'package:tinta_naplo/widgets/tinta_liquid_glass.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    TintaLiquidGlassManager.resetForTesting();
    UserProfilePrefs.syncActiveGlobals(const UserProfilePrefs());
  });

  tearDown(() {
    TintaLiquidGlassManager.resetForTesting();
  });

  group('Part A: Subject-Specific Minimalist Monochrome SVG Icon System', () {
    test('normalizes Hungarian diacritics and maps core school & technical subjects', () {
      expect(
        normalizeHungarianSubjectText('Adatbázis-kezelés I.'),
        'adatbazis kezeles i',
      );
      expect(
        resolveSubjectIconKind('Adatbázis-kezelés I.'),
        SubjectIconKind.database,
      );
      expect(resolveSubjectIconKind('Matematika'), SubjectIconKind.math);
      expect(resolveSubjectIconKind('Matematika emelt'), SubjectIconKind.math);
      expect(resolveSubjectIconKind('Történelem'), SubjectIconKind.history);
      expect(
        resolveSubjectIconKind('Magyar nyelv és irodalom'),
        SubjectIconKind.literature,
      );
      expect(resolveSubjectIconKind('Irodalom'), SubjectIconKind.literature);
      expect(resolveSubjectIconKind('Testnevelés'), SubjectIconKind.pe);
      expect(
        resolveSubjectIconKind('Angol nyelv'),
        SubjectIconKind.foreignLanguage,
      );
      expect(
        resolveSubjectIconKind('Német nyelv'),
        SubjectIconKind.foreignLanguage,
      );
      expect(resolveSubjectIconKind('Hálózatok I.'), SubjectIconKind.networking);
      expect(
        resolveSubjectIconKind('IKT projektmunka I.'),
        SubjectIconKind.computerScience,
      );
      expect(
        resolveSubjectIconKind('Digitális kultúra'),
        SubjectIconKind.computerScience,
      );
      expect(
        resolveSubjectIconKind('Asztali alkalmazások fejlesztése'),
        SubjectIconKind.computerScience,
      );
      expect(resolveSubjectIconKind('Fizika'), SubjectIconKind.physics);
      expect(resolveSubjectIconKind('Kémia'), SubjectIconKind.chemistry);
      expect(resolveSubjectIconKind('Biológia'), SubjectIconKind.biology);
      expect(resolveSubjectIconKind('Környezetismeret'), SubjectIconKind.biology);
      expect(resolveSubjectIconKind('Földrajz'), SubjectIconKind.geography);
      expect(resolveSubjectIconKind('Ének-zene'), SubjectIconKind.music);
      expect(
        resolveSubjectIconKind('Rajz és vizuális kultúra'),
        SubjectIconKind.art,
      );
      expect(resolveSubjectIconKind('Osztályfőnöki'), SubjectIconKind.homeroom);
      expect(
        resolveSubjectIconKind('Egyéb választható tárgy'),
        SubjectIconKind.fallback,
      );
      expect(resolveSubjectIconKind('Konfliktuskezelés'), SubjectIconKind.fallback);
    });

    testWidgets(
      'Exam detail popup replaces period circle (2.) with matching SubjectIconBadge and keeps period in subtitle',
      (tester) async {
        final dbSubject = Subject(
          uid: 'subj-db',
          name: 'Adatbázis-kezelés I.',
          category: NameUidDesc(
            uid: 'cat-it',
            name: 'Informatika',
            description: 'Informatika',
          ),
          sortIndex: 1,
        );
        final exam = Test(
          uid: 'exam-db-1',
          date: DateTime(2026, 12, 4, 9, 0),
          reportDate: DateTime(2026, 11, 28, 12, 0),
          teacherName: 'Kovács Péter',
          lessonNumber: 2,
          subject: dbSubject,
          subjectName: 'Adatbázis-kezelés I.',
          theme: 'SQL JOIN lekérdezések',
          method: NameUidDesc(
            uid: 'm-1',
            name: 'Dolgozat',
            description: 'Írásbeli témazáró dolgozat',
          ),
          classGroup: UidObj(uid: 'cg-1'),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: OledTheme.buildTheme(prefs: const UserProfilePrefs()),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: GestureDetector(
                    onTap: () => showTestInspectionModal(
                      context,
                      exam,
                      prefs: const UserProfilePrefs(),
                      heroTag: 'home_test_exam-db-1',
                    ),
                    child: Hero(
                      tag: 'home_test_exam-db-1',
                      createRectTween: createLinearHeroRectTween,
                      flightShuttleBuilder: buildBoomerangBadgeHeroShuttle,
                      placeholderBuilder: (context, heroSize, _) => Opacity(
                        opacity: 0.25,
                        child: SizedBox.fromSize(
                          size: heroSize,
                          child: const SubjectIconBadge(
                            subjectName: 'Adatbázis-kezelés I.',
                            size: 40,
                          ),
                        ),
                      ),
                      child: const SubjectIconBadge(
                        key: ValueKey<String>('card-badge'),
                        subjectName: 'Adatbázis-kezelés I.',
                        size: 40,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        final cardContainer = tester.widget<Container>(
          find.descendant(
            of: find.byKey(const ValueKey<String>('card-badge')),
            matching: find.byType(Container),
          ),
        );
        final cardDeco = cardContainer.decoration! as BoxDecoration;
        expect(cardDeco.color, SubjectIconBadge.darkSurfaceColor);
        final cardIcon = tester.widget<SubjectIcon>(
          find.descendant(
            of: find.byKey(const ValueKey<String>('card-badge')),
            matching: find.byType(SubjectIcon),
          ),
        );
        expect(cardIcon.kind, SubjectIconKind.database);
        expect(cardIcon.color, SubjectIconBadge.darkGlyphColor);

        await tester.tap(find.byKey(const ValueKey<String>('card-badge')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('exam-modal-subject-badge')),
          findsOneWidget,
        );
        expect(find.text('2.'), findsNothing);
        expect(find.text('Adatbázis-kezelés I. • 2. óra'), findsOneWidget);
        expect(find.text('SQL JOIN lekérdezések'), findsOneWidget);

        final modalIcon = tester.widget<SubjectIcon>(
          find.descendant(
            of: find.byKey(const ValueKey<String>('exam-modal-subject-badge')),
            matching: find.byType(SubjectIcon),
          ),
        );
        expect(modalIcon.kind, SubjectIconKind.database);
      },
    );
  });

  group('Part B: liquid_glass_renderer Optical Refraction, Physics & Clean Removal of Custom Shader', () {
    test('devRealLiquidGlassEnabled and safe clamped LiquidGlassTuning parameters default cleanly, migrate legacy keys, & persist via JSON', () async {
      const defaults = UserProfilePrefs();
      expect(defaults.devRealLiquidGlassEnabled, isFalse);
      final defaultTuning =
          LiquidGlassTuning.fromJson(defaults.devLiquidGlassTuningMap);
      expect(defaultTuning, LiquidGlassTuning.defaults);
      expect(defaultTuning.refraction, closeTo(16.0, 0.001));
      expect(defaultTuning.chromaticAberration, closeTo(0.15, 0.001));
      expect(defaultTuning.blur, closeTo(6.0, 0.001));
      expect(defaultTuning.lightIntensity, closeTo(0.60, 0.001));

      // Unsafe out-of-range values clamp strictly to safe optical bounds.
      final tuned = defaults
          .withDevRealLiquidGlassEnabled(true)
          .withDevLiquidGlassTuning(
            refraction: 24.5,
            chromaticAberration: 9.0, // clamps to 1.0
            blur: 14.0,
            lightIntensity: 0.85,
          );
      expect(tuned.devRealLiquidGlassEnabled, isTrue);

      final roundTripped = UserProfilePrefs.fromJson(tuned.toJson());
      expect(roundTripped.devRealLiquidGlassEnabled, isTrue);
      final parsedTuning =
          LiquidGlassTuning.fromJson(roundTripped.devLiquidGlassTuningMap);
      expect(parsedTuning.refraction, closeTo(24.5, 0.001));
      expect(parsedTuning.chromaticAberration, closeTo(1.0, 0.001));
      expect(parsedTuning.blur, closeTo(14.0, 0.001));
      expect(parsedTuning.lightIntensity, closeTo(0.85, 0.001));

      // Maps cleanly into liquid_glass_renderer LiquidGlassSettings
      final rendererSettings = parsedTuning.toRendererSettings(
        brightness: Brightness.dark,
      );
      expect(rendererSettings.refractionHeight, greaterThan(0));
      expect(rendererSettings.frost, closeTo(14.0, 0.01));

      final settings = SettingsProvider(initialPrefs: defaults);
      await settings.setDevRealLiquidGlassEnabled(true);
      expect(settings.prefs.devRealLiquidGlassEnabled, isTrue);
      expect(UserProfilePrefs.activeDevRealLiquidGlassEnabled, isTrue);
    });

    testWidgets(
      'TintaLiquidGlassBox renders icon button, profile avatar, and modal bottom sheet cleanly with FakeGlass fallback when shader filter is unavailable',
      (tester) async {
        TintaLiquidGlassManager.isShaderFilterSupportedOverride = false;
        final enabledPrefs = const UserProfilePrefs(
          liquidGlassEnabled: true,
          christmasModeEnabled: true,
        ).withDevRealLiquidGlassEnabled(true);
        UserProfilePrefs.syncActiveGlobals(enabledPrefs);

        const iconBtnKey = ValueKey<String>('lg-icon-btn');
        const avatarKey = ValueKey<String>('lg-avatar-host');
        const sheetKey = ValueKey<String>('lg-modal-sheet');

        await tester.pumpWidget(
          MaterialApp(
            theme: OledTheme.buildTheme(prefs: enabledPrefs),
            home: Scaffold(
              body: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TintaLiquidGlassBox(
                        key: iconBtnKey,
                        borderRadius: BorderRadius.circular(999),
                        refractionHeight: 12,
                        enableStretch: true,
                        child: const SizedBox(
                          width: 40,
                          height: 40,
                          child: Center(
                            child: Icon(Icons.mail_outline_rounded, size: 20),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ProfileTopBarAvatar(
                        key: avatarKey,
                        prefs: enabledPrefs,
                        onTap: () {},
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  FrostedBottomSheetSurface(
                    key: sheetKey,
                    prefs: enabledPrefs,
                    topRadius: 28,
                    includeSafeAreaBottom: false,
                    padding: const EdgeInsets.all(16),
                    child: const Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Hibajelentés'),
                        SizedBox(height: 8),
                        Text('Alkalmazás beállítások'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.mail_outline_rounded), findsOneWidget);
        expect(tester.getSize(find.byKey(iconBtnKey)), const Size(40, 40));
        expect(find.byIcon(Icons.person_rounded), findsOneWidget);
        expect(find.byIcon(Icons.ac_unit_rounded), findsOneWidget);
        expect(find.text('Hibajelentés'), findsOneWidget);
        expect(find.text('Alkalmazás beállítások'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(iconBtnKey),
            matching: find.byType(FakeGlass),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Fallback rendering works cleanly when devRealLiquidGlassEnabled is false or shader filter is unavailable',
      (tester) async {
        TintaLiquidGlassManager.isShaderFilterSupportedOverride = false;
        var toggleVal = false;
        var sliderVal = 0.5;
        const disabledPrefs = UserProfilePrefs(liquidGlassEnabled: true);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  LiquidGlassToggle(
                    value: toggleVal,
                    prefs: disabledPrefs,
                    onChanged: (v) => toggleVal = v,
                  ),
                  LiquidGlassSlider(
                    value: sliderVal,
                    prefs: disabledPrefs,
                    onChanged: (v) => sliderVal = v,
                  ),
                  const FrostedBottomSheetSurface(
                    prefs: disabledPrefs,
                    includeSafeAreaBottom: false,
                    child: Text('Standard Blur Sheet'),
                  ),
                ],
              ),
            ),
          ),
        );
        expect(TintaLiquidGlassManager.isRealGlassActive(disabledPrefs), isFalse);
        expect(find.byType(Switch), findsOneWidget);
        expect(find.byType(Slider), findsOneWidget);
        expect(find.text('Standard Blur Sheet'), findsOneWidget);

        final enabledPrefs = disabledPrefs.withDevRealLiquidGlassEnabled(true);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  LiquidGlassToggle(
                    value: toggleVal,
                    prefs: enabledPrefs,
                    onChanged: (v) => toggleVal = v,
                  ),
                  LiquidGlassSlider(
                    value: sliderVal,
                    prefs: enabledPrefs,
                    onChanged: (v) => sliderVal = v,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(lgw.GlassSwitch), findsOneWidget);
        expect(find.byType(lgw.GlassSlider), findsOneWidget);
        await tester.tap(find.byType(LiquidGlassToggle));
        await tester.pumpAndSettle();
        expect(toggleVal, isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Bottom Navigation Bar, Filter Tab Bar, and lightweight SoftGlassCard render smoothly with LiquidStretch',
      (tester) async {
        TintaLiquidGlassManager.isShaderFilterSupportedOverride = false;
        final enabledPrefs = const UserProfilePrefs(
          liquidGlassEnabled: true,
        ).withDevRealLiquidGlassEnabled(true);
        UserProfilePrefs.syncActiveGlobals(enabledPrefs);
        final settings = SettingsProvider(initialPrefs: enabledPrefs);
        final theme = ThemeProvider(settings);
        final commute = CommuteProvider(settings);
        addTearDown(() {
          settings.dispose();
          theme.dispose();
          commute.dispose();
        });

        await tester.pumpWidget(
          AppProvidersScope(
            settings: settings,
            theme: theme,
            commute: commute,
            child: MaterialApp(
              theme: OledTheme.buildTheme(prefs: enabledPrefs),
              home: Scaffold(
                body: Column(
                  children: [
                    LiquidGlassSurface(
                      prefs: enabledPrefs,
                      isDockStyle: true,
                      borderRadius: BorderRadius.circular(32),
                      child: LiquidSpringPillTrack(
                        itemCount: 3,
                        selectedIndex: 0,
                        height: 60,
                        liquidGlassEnabled: true,
                        onSelected: (_) {},
                        pillBuilder: (_, _) =>
                            const LiquidGlassPillSurface(pressProgress: 0.0),
                        itemBuilder: (_, idx, _) => Center(child: Text('Tab$idx')),
                      ),
                    ),
                    const SizedBox(height: 16),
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
                    const SizedBox(height: 12),
                    SoftGlassCard(
                      key: const ValueKey<String>('lightweight-scroll-card'),
                      prefs: enabledPrefs,
                      child: const Text('Lightweight Card'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Összes'), findsOneWidget);
        expect(find.text('Jegyek'), findsOneWidget);
        expect(find.text('Házik'), findsOneWidget);
        expect(find.text('Számonkérések'), findsOneWidget);
        expect(find.text('Lightweight Card'), findsOneWidget);
        // Scrolling cards use lightweight translucent frosted surface WITHOUT LiquidStretch or BackdropFilter!
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('lightweight-scroll-card')),
            matching: find.byKey(
              const ValueKey<String>('real-glass-translucent-card'),
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('lightweight-scroll-card')),
            matching: find.byType(BackdropFilter),
          ),
          findsNothing,
        );
      },
    );

    testWidgets(
      'Developer Options exposes Valódi Liquid Glass toggle, Impeller status badge, 4 safe-clamped sliders, and Visszaállítás reset',
      (tester) async {
        TintaLiquidGlassManager.isShaderFilterSupportedOverride = false;
        UserProfilePrefs current = const UserProfilePrefs(
          liquidGlassEnabled: true,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: OledTheme.buildTheme(prefs: current),
            home: StatefulBuilder(
              builder: (context, setState) => Scaffold(
                body: SingleChildScrollView(
                  child: DeveloperOptionsMenuList(
                    prefs: current,
                    onPrefsChanged: (next) => setState(() => current = next),
                    kretaClient: KretaClient(),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Valódi Liquid Glass'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('dev-real-liquid-glass-support-badge')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('dev-lg-slider-refraction')),
          findsNothing,
        );

        final toggle = find.byKey(
          const ValueKey<String>('dev-real-liquid-glass-switch'),
        );
        await tester.ensureVisible(toggle);
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(current.devRealLiquidGlassEnabled, isTrue);

        final refSlider = tester.widget<LiquidGlassSlider>(
          find.byKey(const ValueKey<String>('dev-lg-slider-refraction')),
        );
        final dispSlider = tester.widget<LiquidGlassSlider>(
          find.byKey(const ValueKey<String>('dev-lg-slider-dispersion')),
        );
        final blurSlider = tester.widget<LiquidGlassSlider>(
          find.byKey(const ValueKey<String>('dev-lg-slider-blur')),
        );
        final hiSlider = tester.widget<LiquidGlassSlider>(
          find.byKey(const ValueKey<String>('dev-lg-slider-highlight')),
        );

        expect(refSlider.min, 0.0);
        expect(refSlider.max, 30.0);
        expect(dispSlider.min, 0.0);
        expect(dispSlider.max, 1.0);
        expect(blurSlider.min, 0.0);
        expect(blurSlider.max, 20.0);
        expect(hiSlider.min, 0.0);
        expect(hiSlider.max, 1.0);
        expect(
          find.byKey(const ValueKey<String>('dev-lg-tuning-reset')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'AboutAppScreen removes Kyant0 attribution and shows minimized single-line Tinta disclaimer footer',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: OledTheme.buildTheme(prefs: const UserProfilePrefs()),
            home: AboutAppScreen(
              prefs: const UserProfilePrefs(),
              onPrefsChanged: (_) {},
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));

        expect(
          find.byKey(const ValueKey<String>('about-kyant-liquid-glass-credit')),
          findsNothing,
        );
        expect(find.textContaining('Kyant0'), findsNothing);

        final footer = find.byKey(
          const ValueKey<String>('about-tinta-disclaimer-footer'),
        );
        await tester.scrollUntilVisible(
          footer,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(footer, findsOneWidget);
        final footerText = tester.widget<Text>(
          find.descendant(of: footer, matching: find.byType(Text)),
        );
        expect(footerText.style?.fontSize, lessThanOrEqualTo(11.5));
      },
    );

    test('Old custom shader files are completely deleted and liquid_glass_renderer is wired in pubspec & main.dart', () {
      expect(File('shaders/apple_liquid_glass.frag').existsSync(), isFalse);
      expect(File('shaders/kyant_liquid_glass.frag').existsSync(), isFalse);
      expect(File('lib/widgets/liquid_glass_lens.dart').existsSync(), isFalse);

      final pubspec = File('pubspec.yaml').readAsStringSync();
      final mainSrc = File('lib/main.dart').readAsStringSync();
      expect(pubspec, contains('liquid_glass_renderer:'));
      expect(pubspec, isNot(contains('apple_liquid_glass.frag')));
      expect(mainSrc, contains('TintaLiquidGlassManager.precache()'));
    });
  });
}
