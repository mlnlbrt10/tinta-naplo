import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tinta_naplo/screens/login_screen.dart';
import 'package:tinta_naplo/services/token_storage_service.dart';
import 'package:tinta_naplo/theme/oled_theme.dart';
import 'package:tinta_naplo/widgets/device_mockup_3d.dart';
import 'package:tinta_naplo/widgets/tinta_toast.dart';

void main() {
  testWidgets(
    'LoginScreen renders 3D DeviceMockup3D on calm #0A0D0B OLED, 5 platform slides, capsule dots, and single CTA',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      bool webAuthTapped = false;
      const prefs = UserProfilePrefs(themeStyle: AppThemeStyle.oledPureBlack);

      await tester.pumpWidget(
        MaterialApp(
          theme: OledTheme.buildTheme(prefs: prefs),
          home: LoginScreen(
            prefs: prefs,
            onLaunchWebAuth: () => webAuthTapped = true,
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(TextField), findsNothing);
      expect(find.byType(TextFormField), findsNothing);
      expect(find.text('Készen állsz valami igazán jóra?'), findsNothing);

      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, const Color(0xFF0A0D0B));

      expect(find.text('Tinta Napló'), findsOneWidget);
      expect(find.byType(DeviceMockup3D), findsOneWidget);
      expect(find.text('Bejelentkezés KRÉTA-val'), findsOneWidget);

      // Slide 1 copy + 5 capsule dots (0..4)
      expect(find.text('Minden egy pillantásra'), findsAtLeastNWidgets(1));
      expect(
        find.byKey(const ValueKey<String>('login-slide-dot-0')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('login-slide-dot-4')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('login-slide-dot-5')),
        findsNothing,
      );

      bool hasAssetImage(String assetPath) => find
          .byWidgetPredicate(
            (w) =>
                w is Image &&
                w.image is AssetImage &&
                (w.image as AssetImage).assetName == assetPath,
          )
          .evaluate()
          .isNotEmpty;

      expect(hasAssetImage('assets/screenshots/android_home.png'), isTrue);

      await tester.tap(find.byKey(const ValueKey<String>('login-slide-dot-1')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 550));
      expect(find.text('Ösztöndíjkalkulátor'), findsAtLeastNWidgets(1));

      await tester.tap(find.byKey(const ValueKey<String>('login-slide-dot-2')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 550));
      expect(find.text('Utazás az órarendben'), findsAtLeastNWidgets(1));

      await tester.tap(find.byKey(const ValueKey<String>('login-slide-dot-3')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 550));
      expect(find.text('Építsd a szériádat'), findsAtLeastNWidgets(1));

      await tester.tap(find.byKey(const ValueKey<String>('login-slide-dot-4')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 550));
      expect(find.text('Tinta Napló Wrapped'), findsAtLeastNWidgets(1));
      expect(hasAssetImage('assets/screenshots/android_wrapped.png'), isTrue);

      await tester.tap(find.text('Bejelentkezés KRÉTA-val'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(webAuthTapped, isTrue);

      // Footer link below CTA opens Privacy & Legal modal
      final footerLink = find.text('Nem hivatalos e-KRÉTA kliens • Adatvédelem');
      expect(footerLink, findsOneWidget);
      expect(
        tester.getRect(footerLink).top,
        greaterThan(tester.getRect(find.text('Bejelentkezés KRÉTA-val')).bottom),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('login-privacy-legal-link')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('Adatvédelem és jogi nyilatkozat'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Adatvédelem és jogi nyilatkozat'), findsNothing);
    },
  );

  testWidgets(
    'LoginScreen renders iPhone 12 mini 3D silhouette with ios_* screenshots on TargetPlatform.iOS',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      const prefs = UserProfilePrefs(themeStyle: AppThemeStyle.oledPureBlack);
      await tester.pumpWidget(
        MaterialApp(
          theme: OledTheme.buildTheme(prefs: prefs),
          home: LoginScreen(
            prefs: prefs,
            onLaunchWebAuth: () {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));

      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Image &&
              w.image is AssetImage &&
              (w.image as AssetImage).assetName ==
                  'assets/screenshots/ios_home.png',
        ),
        findsOneWidget,
      );
      expect(find.text('Bejelentkezés KRÉTA-val'), findsOneWidget);
    },
  );

  testWidgets(
    'LoginScreen renders without overflow on compact 360x640 screens across slides',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      const prefs = UserProfilePrefs(themeStyle: AppThemeStyle.oledPureBlack);
      await tester.pumpWidget(
        MaterialApp(
          theme: OledTheme.buildTheme(prefs: prefs),
          home: LoginScreen(
            prefs: prefs,
            onLaunchWebAuth: () {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));

      for (int i = 0; i < 4; i++) {
        await tester.drag(find.byType(PageView), const Offset(-200, 0));
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(find.text('Tinta Napló Wrapped'), findsAtLeastNWidgets(1));
      expect(find.text('Bejelentkezés KRÉTA-val'), findsOneWidget);
    },
  );

  testWidgets(
    'TintaToast mounts on root overlay anchored near top and replaces previous toast cleanly',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  ElevatedButton(
                    onPressed: () => TintaToast.info(context, 'Első üzenet'),
                    child: const Text('First'),
                  ),
                  ElevatedButton(
                    onPressed: () =>
                        TintaToast.success(context, 'Második sikeres üzenet'),
                    child: const Text('Second'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('First'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Első üzenet'), findsOneWidget);

      final rect = tester.getRect(find.text('Első üzenet'));
      expect(rect.top, lessThan(120.0));

      await tester.tap(find.text('Second'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Első üzenet'), findsNothing);
      expect(find.text('Második sikeres üzenet'), findsOneWidget);

      TintaToast.dismissCurrent();
      await tester.pump();
    },
  );
}
