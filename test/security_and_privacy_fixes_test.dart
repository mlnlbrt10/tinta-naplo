import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tinta_naplo/services/token_storage_service.dart';
import 'package:tinta_naplo/widgets/privacy_legal_modal.dart';

StoredSession _session({
  required String accessToken,
  required String refreshToken,
  String instituteCode = 'inst1',
  String userName = 'student1',
  DateTime? expiresAt,
}) =>
    StoredSession(
      accessToken: accessToken,
      refreshToken: refreshToken,
      idToken: 'id_$accessToken',
      instituteCode: instituteCode,
      userName: userName,
      expiresAt: expiresAt ?? DateTime(2027, 1, 2, 12, 0),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );
  const tokenStorage = TokenStorageService(storage: secureStorage);

  setUp(() async {
    TokenStorageService.externalSessionFallbackLoader = null;
    TokenStorageService.clearReauthRequired();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    await tokenStorage.clearSession(
      caller: 'test.setUp',
      reason: 'reset',
      isUserInitiated: true,
    );
  });

  group('Token storage encryption & legacy SharedPreferences cleanup', () {
    test('saveSession writes tokens strictly to FlutterSecureStorage', () async {
      final session = _session(
        accessToken: 'acc_secure_only',
        refreshToken: 'ref_secure_only',
      );
      await tokenStorage.saveSession(session);
      await tokenStorage.upsertSavedAccount(
        session,
        studentName: 'Teszt Elek',
      );

      final sp = await SharedPreferences.getInstance();
      expect(sp.containsKey('kreta_session_backup_v2'), isFalse);
      expect(sp.containsKey('kreta_saved_accounts_v1'), isFalse);
      expect(sp.containsKey('kreta_access_token'), isFalse);
      expect(sp.containsKey('kreta_refresh_token'), isFalse);
      expect(sp.containsKey('kreta_id_token'), isFalse);

      expect(await secureStorage.read(key: 'kreta_access_token'), 'acc_secure_only');
      expect(await secureStorage.read(key: 'kreta_refresh_token'), 'ref_secure_only');
      expect(await secureStorage.read(key: 'kreta_saved_accounts_v1'), isNotNull);
    });

    test(
      'loadSession migrates legacy kreta_session_backup_v2 only when secure storage is empty and immediately deletes plaintext keys',
      () async {
        final legacyJson = jsonEncode(<String, dynamic>{
          'accessToken': 'legacy_acc',
          'refreshToken': 'legacy_ref',
          'idToken': 'legacy_id',
          'instituteCode': 'inst_leg',
          'userName': 'user_leg',
          'expiresAt': DateTime(2027, 1, 3, 10, 0).toIso8601String(),
        });
        SharedPreferences.setMockInitialValues(<String, Object>{
          'kreta_session_backup_v2': legacyJson,
          'kreta_access_token': 'stale_plain_acc',
          'kreta_refresh_token': 'stale_plain_ref',
          'kreta_id_token': 'stale_plain_id',
        });

        final loaded = await tokenStorage.loadSession();
        expect(loaded, isNotNull);
        expect(loaded!.accessToken, 'legacy_acc');
        expect(loaded.refreshToken, 'legacy_ref');

        expect(await secureStorage.read(key: 'kreta_access_token'), 'legacy_acc');
        expect(await secureStorage.read(key: 'kreta_refresh_token'), 'legacy_ref');

        final sp = await SharedPreferences.getInstance();
        expect(sp.containsKey('kreta_session_backup_v2'), isFalse);
        expect(sp.containsKey('kreta_access_token'), isFalse);
        expect(sp.containsKey('kreta_refresh_token'), isFalse);
        expect(sp.containsKey('kreta_id_token'), isFalse);
      },
    );

    test(
      'loadSession keeps secure storage session when non-empty and deletes stale kreta_session_backup_v2',
      () async {
        final secure = _session(
          accessToken: 'secure_acc',
          refreshToken: 'secure_ref',
          expiresAt: DateTime(2027, 1, 1, 10, 0),
        );
        await tokenStorage.saveSession(secure);

        final newerPlaintextBackup = jsonEncode(<String, dynamic>{
          'accessToken': 'plain_acc',
          'refreshToken': 'plain_ref',
          'idToken': 'plain_id',
          'instituteCode': 'inst1',
          'userName': 'student1',
          'expiresAt': DateTime(2027, 1, 5, 10, 0).toIso8601String(),
        });
        final sp = await SharedPreferences.getInstance();
        await sp.setString('kreta_session_backup_v2', newerPlaintextBackup);

        final loaded = await tokenStorage.loadSession();
        expect(loaded, isNotNull);
        expect(loaded!.accessToken, 'secure_acc');
        expect(loaded.refreshToken, 'secure_ref');
        expect(sp.containsKey('kreta_session_backup_v2'), isFalse);
      },
    );

    test(
      'loadSavedAccounts migrates legacy plaintext kreta_saved_accounts_v1 into secure storage and removes it from SharedPreferences',
      () async {
        final legacyAccounts = jsonEncode(<Map<String, dynamic>>[
          SavedKretaAccount(
            accountKey: 'inst1|student1',
            session: _session(
              accessToken: 'acc_saved_leg',
              refreshToken: 'ref_saved_leg',
            ),
            studentName: 'Teszt Anna',
          ).toJson(),
        ]);
        SharedPreferences.setMockInitialValues(<String, Object>{
          'kreta_saved_accounts_v1': legacyAccounts,
        });

        final accounts = await tokenStorage.loadSavedAccounts();
        expect(accounts, hasLength(1));
        expect(accounts.first.session.accessToken, 'acc_saved_leg');

        final sp = await SharedPreferences.getInstance();
        expect(sp.containsKey('kreta_saved_accounts_v1'), isFalse);
        expect(await secureStorage.read(key: 'kreta_saved_accounts_v1'), isNotNull);
      },
    );

    test(
      'clearSession removes legacy unencrypted token keys from SharedPreferences and clears secure storage session',
      () async {
        await tokenStorage.saveSession(
          _session(accessToken: 'acc_del', refreshToken: 'ref_del'),
        );
        final sp = await SharedPreferences.getInstance();
        await sp.setString('kreta_session_backup_v2', '{"accessToken":"x"}');
        await sp.setString('kreta_access_token', 'x');
        await sp.setString('kreta_refresh_token', 'x');
        await sp.setString('kreta_id_token', 'x');

        await tokenStorage.clearSession(isUserInitiated: true);

        expect(sp.containsKey('kreta_session_backup_v2'), isFalse);
        expect(sp.containsKey('kreta_access_token'), isFalse);
        expect(sp.containsKey('kreta_refresh_token'), isFalse);
        expect(sp.containsKey('kreta_id_token'), isFalse);
        expect(await secureStorage.read(key: 'kreta_access_token'), isNull);
        expect(await secureStorage.read(key: 'kreta_refresh_token'), isNull);
      },
    );

    test('native Android Kotlin files no longer write plaintext session backups', () {
      final bridgeSrc = File(
        'android/app/src/main/kotlin/hu/mlnlbrt/tintanaplo/WearSessionBridge.kt',
      ).readAsStringSync();
      final workerSrc = File(
        'android/app/src/main/kotlin/hu/mlnlbrt/tintanaplo/KretaSyncWorker.kt',
      ).readAsStringSync();

      expect(bridgeSrc, isNot(contains('.putString(FLUTTER_SESSION_BACKUP_KEY')));
      expect(bridgeSrc, contains('.remove(FLUTTER_SESSION_BACKUP_KEY)'));
      expect(workerSrc, isNot(contains('.putString(KEY_SESSION_BACKUP')));
      expect(workerSrc, isNot(contains('flutter.kreta_saved_accounts_v1')));
      expect(workerSrc, contains('.remove(KEY_SESSION_BACKUP)'));
    });
  });

  group('Privacy policy disclosures', () {
    testWidgets(
      'Privacy modal accurately lists description, attachments, reporter token, Vercel, and Cloudflare with no en/em dashes',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (ctx) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => showPrivacyAndLegalModal(ctx),
                  child: const Text('OpenPrivacy'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('OpenPrivacy'));
        await tester.pumpAndSettle();

        expect(find.textContaining('leírás'), findsOneWidget);
        expect(find.textContaining('csatolmányok'), findsOneWidget);
        expect(find.textContaining('reporter token'), findsOneWidget);
        expect(find.textContaining('Vercel'), findsOneWidget);
        expect(find.textContaining('Cloudflare'), findsOneWidget);
        expect(find.textContaining('FormSubmit'), findsNothing);
        expect(
          find.textContaining('kizárólag minimalizált technikai metaadatok'),
          findsNothing,
        );

        final src = File('lib/widgets/privacy_legal_modal.dart').readAsStringSync();
        expect(src.contains('\u2013'), isFalse);
        expect(src.contains('\u2014'), isFalse);
      },
    );
  });
}
