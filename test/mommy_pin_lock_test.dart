import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tinta_naplo/providers/app_providers.dart';
import 'package:tinta_naplo/screens/developer_options_screen.dart';
import 'package:tinta_naplo/services/token_storage_service.dart';
import 'package:tinta_naplo/theme/oled_theme.dart';
import 'package:tinta_naplo/utils/greeting_utils.dart';
import 'package:tinta_naplo/utils/mommy_helper.dart';

void main() {
  // Synthetic test PIN & digest used strictly for isolated test verification.
  const syntheticPin = '123456';
  final syntheticHash = MommyHelper.hashPin(syntheticPin);

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    UserProfilePrefs.syncActiveGlobals(const UserProfilePrefs());
  });

  group('SHA-256 PIN lock helper & persisted unlock state', () {
    test('verifyUnlockPin validates 6-digit numeric format against SHA-256 hash',
        () {
      expect(
        MommyHelper.verifyUnlockPin(
          syntheticPin,
          expectedHashOverride: syntheticHash,
        ),
        isTrue,
      );
      expect(
        MommyHelper.verifyUnlockPin(
          ' $syntheticPin ',
          expectedHashOverride: syntheticHash,
        ),
        isTrue,
      );
      expect(
        MommyHelper.verifyUnlockPin(
          '654321',
          expectedHashOverride: syntheticHash,
        ),
        isFalse,
      );
      expect(
        MommyHelper.verifyUnlockPin(
          '12345',
          expectedHashOverride: syntheticHash,
        ),
        isFalse,
      );
      expect(
        MommyHelper.verifyUnlockPin(
          '12345a',
          expectedHashOverride: syntheticHash,
        ),
        isFalse,
      );
    });

    test(
        'Mommy Mode stays inactive while mommy_mode_unlocked is false even with legacy extras',
        () async {
      final legacyLocked = const UserProfilePrefs(
        extras: <String, dynamic>{
          'devMommyModeEnabled': true,
          'devMommyModeTier': 'explicit',
          'mommy_mode_unlocked': false,
        },
      );
      expect(legacyLocked.mommyModeUnlocked, isFalse);
      expect(legacyLocked.devMommyModeEnabled, isFalse);
      expect(legacyLocked.isDevMommyExplicitActive, isFalse);

      UserProfilePrefs.syncActiveGlobals(legacyLocked);
      expect(MommyHelper.isUnlocked, isFalse);
      expect(MommyHelper.isEnabled, isFalse);
      expect(MommyHelper.isExplicit, isFalse);

      final greeting = GreetingUtils.buildGreeting(
        now: DateTime(2026, 12, 1, 9, 0),
        name: 'Bence',
      );
      expect(greeting.toLowerCase(), isNot(contains('mommy')));

      // Persisting and reloading when unlocked == false keeps lock enforced.
      await TokenStorageService.saveProfilePrefsToSharedPrefs(
        const UserProfilePrefs(
          extras: <String, dynamic>{
            'devMommyModeEnabled': true,
            'mommy_mode_unlocked': false,
          },
        ),
      );
      expect(await TokenStorageService.loadMommyModeUnlocked(), isFalse);
      final reloadedLocked =
          await TokenStorageService.loadProfilePrefsFromSharedPrefs();
      expect(reloadedLocked, isNotNull);
      expect(reloadedLocked!.mommyModeUnlocked, isFalse);
      expect(reloadedLocked.devMommyModeEnabled, isFalse);

      // Unlocking allows activation and persists across SharedPreferences.
      final unlocked = const UserProfilePrefs().withMommyModeUnlocked(true)
          .withDevMommyModeEnabled(true);
      await TokenStorageService.saveProfilePrefsToSharedPrefs(unlocked);
      expect(await TokenStorageService.loadMommyModeUnlocked(), isTrue);
      final reloadedUnlocked =
          await TokenStorageService.loadProfilePrefsFromSharedPrefs();
      expect(reloadedUnlocked, isNotNull);
      expect(reloadedUnlocked!.mommyModeUnlocked, isTrue);
      expect(reloadedUnlocked.devMommyModeEnabled, isTrue);
    });

    testWidgets(
        'Developer Options hides Mommy Mode until PIN unlock, then allows Alap/Explicit & Zárolás re-lock',
        (tester) async {
      final settings = SettingsProvider(initialPrefs: const UserProfilePrefs());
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
            theme: OledTheme.buildTheme(prefs: settings.prefs),
            home: AnimatedBuilder(
              animation: settings,
              builder: (ctx, _) => DeveloperAppearanceSubPage(
                initialPrefs: settings.prefs,
                onPrefsChanged: settings.updatePrefs,
                mommyPinHashOverride: syntheticHash,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // While locked: Mommy Mode & tier options are completely absent.
      expect(find.textContaining('Mommy'), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('dev-mommy-mode-switch')),
        findsNothing,
      );

      final unlockTile =
          find.byKey(const ValueKey<String>('dev-special-mode-unlock-tile'));
      await tester.scrollUntilVisible(
        unlockTile,
        140,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(
        tester.element(unlockTile),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      expect(unlockTile, findsOneWidget);
      expect(find.text('Speciális mód feloldása'), findsOneWidget);

      // Tap unlock entry -> PIN dialog appears.
      await tester.tap(unlockTile);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('dev-special-mode-pin-dialog')),
        findsOneWidget,
      );

      // Wrong PIN keeps dialog open with inline error and leaves feature locked.
      await tester.enterText(
        find.byKey(const ValueKey<String>('dev-special-mode-pin-input')),
        '000000',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('dev-special-mode-pin-submit')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Hibás PIN-kód'), findsOneWidget);
      expect(settings.prefs.mommyModeUnlocked, isFalse);

      // Matching 6-digit PIN unlocks and reveals full Mommy Mode controls.
      await tester.enterText(
        find.byKey(const ValueKey<String>('dev-special-mode-pin-input')),
        syntheticPin,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('dev-special-mode-pin-submit')),
      );
      await tester.pumpAndSettle();

      expect(settings.prefs.mommyModeUnlocked, isTrue);
      expect(await TokenStorageService.loadMommyModeUnlocked(), isTrue);
      expect(
        find.byKey(const ValueKey<String>('dev-mommy-mode-switch')),
        findsOneWidget,
      );

      // Enable Mommy Mode -> Alap & Explicit mommy + Zárolás are visible.
      await tester.tap(
        find.byKey(const ValueKey<String>('dev-mommy-mode-switch')),
      );
      await tester.pumpAndSettle();
      expect(settings.prefs.devMommyModeEnabled, isTrue);
      expect(
        find.byKey(const ValueKey<String>('dev-mommy-tier-basic')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('dev-mommy-tier-explicit')),
        findsOneWidget,
      );

      // Tap Zárolás -> re-locks, disables Mommy Mode, and hides controls again.
      final lockBtn = find.byKey(const ValueKey<String>('dev-mommy-lock-btn'));
      await tester.scrollUntilVisible(
        lockBtn,
        80,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(
        tester.element(lockBtn),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      await tester.tap(lockBtn);
      await tester.pumpAndSettle();

      expect(settings.prefs.mommyModeUnlocked, isFalse);
      expect(settings.prefs.devMommyModeEnabled, isFalse);
      expect(await TokenStorageService.loadMommyModeUnlocked(), isFalse);
      expect(find.textContaining('Mommy'), findsNothing);
    });

    testWidgets(
      'DeveloperOptionsMenuList hub does NOT render redundant unlock or Zárolt funkciók entry',
      (tester) async {
        final prefs = const UserProfilePrefs();
        await tester.pumpWidget(
          MaterialApp(
            theme: OledTheme.buildTheme(prefs: prefs),
            home: Scaffold(
              body: ListView(
                children: [
                  DeveloperOptionsMenuList(
                    prefs: prefs,
                    onPrefsChanged: (_) {},
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('dev-hub-special-mode-unlock')),
          findsNothing,
        );
        expect(find.text('Speciális mód feloldása'), findsNothing);
        expect(find.textContaining('Zárolt funkciók'), findsNothing);
      },
    );
  });
}
