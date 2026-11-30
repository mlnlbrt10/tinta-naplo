import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kreta_api/kreta_api.dart';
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
import 'package:tinta_naplo/widgets/liquid_glass_lens.dart';
import 'package:tinta_naplo/widgets/subject_icon.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    LiquidGlassShaderManager.resetForTesting();
    UserProfilePrefs.syncActiveGlobals(const UserProfilePrefs());
  });

  tearDown(() {
    LiquidGlassShaderManager.resetForTesting();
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

  group('Part B: True 1:1 Apple Liquid Glass (Local-Space Impeller Shader & Stateless LiquidGlassLens)', () {
    test('devRealLiquidGlassEnabled and safe clamped tuning parameters default cleanly, migrate legacy scales, & persist via JSON', () async {
      const defaults = UserProfilePrefs();
      expect(defaults.devRealLiquidGlassEnabled, isFalse);
      final defaultTuning =
          LiquidGlassTuning.fromJson(defaults.devLiquidGlassTuningMap);
      expect(defaultTuning, LiquidGlassTuning.defaults);
      expect(defaultTuning.refraction, closeTo(12.0, 0.001));
      expect(defaultTuning.dispersion, closeTo(1.4, 0.001));
      expect(defaultTuning.blur, closeTo(6.0, 0.001));
      expect(defaultTuning.highlight, closeTo(0.55, 0.001));

      // Unsafe out-of-range values clamp strictly to safe optical bounds.
      final tuned = defaults
          .withDevRealLiquidGlassEnabled(true)
          .withDevLiquidGlassTuning(
            refraction: 18.5,
            dispersion: 99.0, // clamps to 3.0
            blur: 14.0,
            highlight: 0.75,
          );
      expect(tuned.devRealLiquidGlassEnabled, isTrue);

      final roundTripped = UserProfilePrefs.fromJson(tuned.toJson());
      expect(roundTripped.devRealLiquidGlassEnabled, isTrue);
      final parsedTuning =
          LiquidGlassTuning.fromJson(roundTripped.devLiquidGlassTuningMap);
      expect(parsedTuning.refraction, closeTo(18.5, 0.001));
      expect(parsedTuning.dispersion, closeTo(3.0, 0.001));
      expect(parsedTuning.blur, closeTo(14.0, 0.001));
      expect(parsedTuning.highlight, closeTo(0.75, 0.001));

      // Legacy *Scale JSON keys migrate cleanly to direct clamped parameters.
      final migrated = LiquidGlassTuning.fromJson(const <String, dynamic>{
        'refractionScale': 1.5,
        'dispersionScale': 1.0,
        'blurScale': 2.0,
        'highlightScale': 1.0,
      });
      expect(migrated.refraction, closeTo(18.0, 0.01));
      expect(migrated.dispersion, closeTo(1.4, 0.01));
      expect(migrated.blur, closeTo(12.0, 0.01));
      expect(migrated.highlight, closeTo(0.55, 0.01));

      final settings = SettingsProvider(initialPrefs: defaults);
      await settings.setDevRealLiquidGlassEnabled(true);
      expect(settings.prefs.devRealLiquidGlassEnabled, isTrue);
      expect(UserProfilePrefs.activeDevRealLiquidGlassEnabled, isTrue);
    });

    test('Uniform index mapping starts strictly at index 2 and NEVER writes Impeller auto-populated indices 0 or 1', () {
      final recorded = <int, double>{};
      final writtenOrder = <int>[];

      LiquidGlassShaderManager.writeUniforms(
        setFloat: (index, value) {
          writtenOrder.add(index);
          recorded[index] = value;
        },
        radiusPx: 72.0,
        refractionHeightPx: 60.0,
        refractionStrengthPx: 36.0,
        dispersionPx: 4.2,
        zoom: 1.08,
        vibrancy: 1.14,
        highlightIntensity: 0.62,
        tintColor: const Color.fromRGBO(20, 24, 34, 0.16),
      );

      expect(recorded.containsKey(0), isFalse);
      expect(recorded.containsKey(1), isFalse);
      expect(writtenOrder, <int>[2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]);
      expect(recorded[2], closeTo(72.0, 0.001)); // uRadiusPx
      expect(recorded[3], closeTo(60.0, 0.001)); // uRefractionHeightPx
      expect(recorded[4], closeTo(36.0, 0.001)); // uRefractionStrength
      expect(recorded[5], closeTo(4.2, 0.001)); // uDispersionPx
      expect(recorded[6], closeTo(1.08, 0.001)); // uZoom
      expect(recorded[7], closeTo(1.14, 0.001)); // uVibrancy
      expect(recorded[8], closeTo(0.62, 0.001)); // uHighlightIntensity
      expect(recorded[9], closeTo(20 / 255.0, 0.005)); // uTintR
      expect(recorded[10], closeTo(24 / 255.0, 0.005)); // uTintG
      expect(recorded[11], closeTo(34 / 255.0, 0.005)); // uTintB
      expect(recorded[12], closeTo(0.16, 0.005)); // uTintA
    });

    testWidgets(
      'LiquidGlassLens renders icon button, profile avatar, and modal bottom sheet children visibly at exact full size with standard ClipRRect + BackdropFilter',
      (tester) async {
        LiquidGlassShaderManager.isShaderFilterSupportedOverride = false;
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
                      LiquidGlassLens(
                        key: iconBtnKey,
                        borderRadius: BorderRadius.circular(999),
                        refractionHeight: 10,
                        refractionStrength: 10,
                        dispersion: 1.0,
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

        // 1. Icon button renders visibly at exact 40x40 full size.
        expect(find.byIcon(Icons.mail_outline_rounded), findsOneWidget);
        expect(tester.getSize(find.byKey(iconBtnKey)), const Size(40, 40));
        expect(
          find.descendant(
            of: find.byKey(iconBtnKey),
            matching: find.byType(ClipRRect),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(iconBtnKey),
            matching: find.byType(BackdropFilter),
          ),
          findsOneWidget,
        );

        // 2. Profile avatar + Christmas snowflake badge BOTH render visibly.
        expect(find.byIcon(Icons.person_rounded), findsOneWidget);
        expect(find.byIcon(Icons.ac_unit_rounded), findsOneWidget);
        final avatarLens = find.descendant(
          of: find.byKey(avatarKey),
          matching: find.byType(LiquidGlassLens),
        );
        expect(avatarLens, findsOneWidget);
        expect(tester.getSize(avatarLens), const Size(42, 42));

        // 3. Modal bottom sheet renders full width with sibling LiquidGlassLens
        // (zero clipping, zero shifting, zero nested BackdropFilter).
        expect(find.text('Hibajelentés'), findsOneWidget);
        expect(find.text('Alkalmazás beállítások'), findsOneWidget);
        final sheetSize = tester.getSize(find.byKey(sheetKey));
        expect(sheetSize.width, greaterThan(300));
        expect(sheetSize.height, greaterThan(60));
        final sheetLens = find.descendant(
          of: find.byKey(sheetKey),
          matching: find.byType(LiquidGlassLens),
        );
        expect(sheetLens, findsOneWidget);
        expect(
          tester.getSize(sheetLens).width,
          closeTo(sheetSize.width - 24, 1.0),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Fallback rendering works cleanly when devRealLiquidGlassEnabled is false or shader filter is unavailable',
      (tester) async {
        LiquidGlassShaderManager.isShaderFilterSupportedOverride = false;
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
        expect(LiquidGlassShaderManager.isRealGlassActive(disabledPrefs), isFalse);
        expect(find.byType(Switch), findsOneWidget);
        expect(find.byType(Slider), findsOneWidget);
        expect(find.byType(LiquidGlassLens), findsNothing);
        expect(find.text('Standard Blur Sheet'), findsOneWidget);
        expect(find.byType(BackdropFilter), findsOneWidget);

        // Now enable devRealLiquidGlassEnabled while shader support is false ->
        // clean blur fallback via LiquidGlassLens with zero crashes.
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

        expect(find.byType(LiquidGlassLens), findsNWidgets(2));
        expect(find.byType(BackdropFilter), findsNWidgets(2));
        await tester.tap(find.byType(LiquidGlassToggle));
        await tester.pumpAndSettle();
        expect(toggleVal, isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Bottom Navigation Bar and Filter Tab Bar use sibling Stack layers with ZERO nested shader BackdropFilters',
      (tester) async {
        LiquidGlassShaderManager.isShaderFilterSupportedOverride = false;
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
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Dock track + dock droplet + filter track + filter droplet = 4 lenses
        expect(find.byType(LiquidGlassLens), findsNWidgets(4));

        // Verify ZERO BackdropFilter is ever nested inside another BackdropFilter!
        final allBackdrops = tester.elementList(find.byType(BackdropFilter));
        expect(allBackdrops, hasLength(4));
        for (final element in allBackdrops) {
          var ancestorIsBackdrop = false;
          element.visitAncestorElements((ancestor) {
            if (ancestor.widget is BackdropFilter) {
              ancestorIsBackdrop = true;
              return false;
            }
            return true;
          });
          expect(
            ancestorIsBackdrop,
            isFalse,
            reason: 'BackdropFilter must NEVER be nested inside another BackdropFilter',
          );
        }

        // Verify tab labels render cleanly and droplet sits in sibling Stack layer.
        expect(find.text('Összes'), findsOneWidget);
        expect(find.text('Jegyek'), findsOneWidget);
        expect(find.text('Házik'), findsOneWidget);
        expect(find.text('Számonkérések'), findsOneWidget);
        final dockStack = tester.widget<Stack>(
          find
              .descendant(
                of: find.byType(LiquidSpringPillTrack),
                matching: find.byType(Stack),
              )
              .first,
        );
        expect(dockStack.children.first, isA<Row>());
        expect(dockStack.children.last, isA<Positioned>());
      },
    );

    testWidgets(
      'Developer Options exposes Valódi Liquid Glass (Kyant0 1:1) toggle, Impeller status badge, 4 safe-clamped sliders, and Visszaállítás reset',
      (tester) async {
        LiquidGlassShaderManager.isShaderFilterSupportedOverride = false;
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

        expect(
          find.text('Valódi Liquid Glass (Kyant0 1:1)'),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('dev-real-liquid-glass-support-badge')),
          findsOneWidget,
        );
        expect(
          find.text('Impeller Shader: Nem támogatott'),
          findsOneWidget,
        );
        // Sliders hidden while toggle is OFF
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

        // Live tuning sliders + safe bounds + reset button now visible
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
        expect(refSlider.max, 24.0);
        expect(refSlider.value, closeTo(12.0, 0.01));

        expect(dispSlider.min, 0.0);
        expect(dispSlider.max, 3.0);
        expect(dispSlider.value, closeTo(1.4, 0.01));

        expect(blurSlider.min, 0.0);
        expect(blurSlider.max, 20.0);
        expect(blurSlider.value, closeTo(6.0, 0.01));

        expect(hiSlider.min, 0.0);
        expect(hiSlider.max, 1.0);
        expect(hiSlider.value, closeTo(0.55, 0.01));

        expect(
          find.byKey(const ValueKey<String>('dev-lg-tuning-reset')),
          findsOneWidget,
        );
        expect(find.text('Fénytörés (Refraction)'), findsOneWidget);
        expect(find.text('Diszperzió (RGB)'), findsOneWidget);
        expect(find.text('Elmosás (Blur)'), findsOneWidget);
        expect(find.text('Perem fényesség'), findsOneWidget);
      },
    );

    testWidgets(
      'AboutAppScreen displays Kyant0/AndroidLiquidGlass Apache-2.0 attribution credit',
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

        final creditFinder = find.byKey(
          const ValueKey<String>('about-kyant-liquid-glass-credit'),
        );
        await tester.scrollUntilVisible(
          creditFinder,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(creditFinder, findsOneWidget);
        expect(
          find.text(
            'Liquid Glass shader inspiráció: Kyant0/AndroidLiquidGlass (Apache-2.0)',
          ),
          findsOneWidget,
        );
        expect(
          find.text('https://github.com/Kyant0/AndroidLiquidGlass'),
          findsOneWidget,
        );
      },
    );

    test('Shader, LiquidGlassLens, and main.dart follow strict Impeller local-space contract & Apache-2.0 attribution', () {
      expect(File('shaders/kyant_liquid_glass.frag').existsSync(), isFalse);
      expect(
        File('lib/widgets/real_liquid_glass_container.dart').existsSync(),
        isFalse,
      );

      final fragSrc = File('shaders/apple_liquid_glass.frag').readAsStringSync();
      final dartSrc =
          File('lib/widgets/liquid_glass_lens.dart').readAsStringSync();
      final mainSrc = File('lib/main.dart').readAsStringSync();

      // Shader contract: local space only, zero uRect, safe UV clamping, solid alpha
      expect(fragSrc, contains('Kyant0/AndroidLiquidGlass'));
      expect(fragSrc, contains('Apache License, Version 2.0'));
      expect(fragSrc, contains('#include <flutter/runtime_effect.glsl>'));
      expect(fragSrc, contains('layout(location = 0) uniform vec2 uSize;'));
      expect(fragSrc, contains('uniform sampler2D uTexture;'));
      expect(fragSrc, contains('uniform float uRadiusPx;'));
      expect(fragSrc, contains('uniform float uRefractionHeightPx;'));
      expect(fragSrc, contains('uniform float uRefractionStrength;'));
      expect(fragSrc, contains('uniform float uDispersionPx;'));
      expect(fragSrc, contains('uniform float uZoom;'));
      expect(fragSrc, contains('uniform float uVibrancy;'));
      expect(fragSrc, contains('uniform float uHighlightIntensity;'));
      expect(fragSrc, contains('uniform float uTintR;'));
      expect(fragSrc, contains('uniform float uTintA;'));
      expect(fragSrc, contains('clamp(sampleCoord / size, vec2(0.002), vec2(0.998))'));
      expect(fragSrc, isNot(contains('uRect')));

      // Dart widget contract: clean StatelessWidget, zero RenderProxyBox / screen-space hacks
      expect(dartSrc, contains('Kyant0/AndroidLiquidGlass'));
      expect(dartSrc, contains('Apache License, Version 2.0'));
      expect(dartSrc, contains('class LiquidGlassLens extends StatelessWidget'));
      expect(dartSrc, isNot(contains('extends RenderProxyBox')));
      expect(dartSrc, isNot(contains('getTransform()')));
      expect(dartSrc, isNot(contains('localToGlobal')));
      expect(dartSrc, isNot(contains('setFloat(0,')));
      expect(dartSrc, isNot(contains('setFloat(1,')));
      expect(dartSrc, contains('ui.ImageFilter.compose'));
      expect(dartSrc, contains('ui.TileMode.mirror'));
      expect(dartSrc, contains('ImageFilter.isShaderFilterSupported'));

      // Preloaded in main() before runApp()
      expect(mainSrc, contains('LiquidGlassShaderManager.preload()'));
    });
  });
}
