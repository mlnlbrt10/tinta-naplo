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
    'LoginScreen renders minimalist OLED + Liquid Glass logo, welcome copy, Login & Demo buttons, and privacy modal without onboarding screenshots',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      bool webAuthTapped = false;
      bool demoTapped = false;
      const prefs = UserProfilePrefs(themeStyle: AppThemeStyle.oledPureBlack);

      await tester.pumpWidget(
        MaterialApp(
          theme: OledTheme.buildTheme(prefs: prefs),
          home: LoginScreen(
            prefs: prefs,
            onLaunchWebAuth: () => webAuthTapped = true,
            onEnterDemoMode: () => demoTapped = true,
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(TextField), findsNothing);
      expect(find.byType(TextFormField), findsNothing);
      expect(find.byType(DeviceMockup3D), findsNothing);

      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, const Color(0xFF000000));

      expect(find.byKey(const ValueKey<String>('login-glowing-logo')), findsOneWidget);
      expect(find.text('Tinta Napló'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('login-kreta-button')), findsOneWidget);
      expect(find.text('Bejelentkezés KRÉTA-val'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('login-demo-mode-button')), findsOneWidget);
      expect(find.text('Demó mód'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('login-kreta-button')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(webAuthTapped, isTrue);

      await tester.tap(find.byKey(const ValueKey<String>('login-demo-mode-button')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(demoTapped, isTrue);

      // Footer privacy link opens Privacy & Legal modal cleanly
      await tester.tap(find.byKey(const ValueKey<String>('login-privacy-button')));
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
    'LoginScreen renders cleanly on TargetPlatform.iOS without onboarding screenshots',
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
            onEnterDemoMode: () {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(DeviceMockup3D), findsNothing);
      expect(find.byKey(const ValueKey<String>('login-glowing-logo')), findsOneWidget);
      expect(find.text('Bejelentkezés KRÉTA-val'), findsOneWidget);
      expect(find.text('Demó mód'), findsOneWidget);
    },
  );

  testWidgets(
    'LoginScreen renders without overflow on compact 360x640 screens',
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
            onEnterDemoMode: () {},
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Tinta Napló'), findsOneWidget);
      expect(find.text('Bejelentkezés KRÉTA-val'), findsOneWidget);
      expect(find.text('Demó mód'), findsOneWidget);
      expect(tester.takeException(), isNull);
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
