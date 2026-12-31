import 'dart:async';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lgw;
import 'package:shared_preferences/shared_preferences.dart';

import 'providers/app_providers.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'screens/webview_login_screen.dart';
import 'services/demo_data_service.dart';
import 'services/dynamic_icon_service.dart';
import 'services/home_widget_sync_service.dart';
import 'services/kreta_client.dart';
import 'services/kreta_notification_service.dart';
import 'services/school_year_schedule_service.dart';
import 'services/tinta_wrapped_service.dart';
import 'services/token_storage_service.dart';
import 'services/wear_sync_service.dart';
import 'theme/oled_theme.dart';
import 'utils/greeting_utils.dart';
import 'utils/platform_support.dart';
import 'utils/uwu_helper.dart';
import 'widgets/christmas_snowfall_overlay.dart';
import 'widgets/real_liquid_glass.dart';
import 'widgets/tinta_liquid_glass.dart';
import 'widgets/tinta_toast.dart';

export 'widgets/tinta_liquid_glass.dart'
    show TintaRouteObserver, appRouteObserver;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!isIOSPlatform) {
    await lgw.LiquidGlassWidgets.initialize();
  }
  String? initialSplashIconKey;
  try {
    initialSplashIconKey = await DynamicIconService.getActiveAlias().timeout(
      const Duration(milliseconds: 80),
      onTimeout: () => null,
    );
  } catch (_) {}
  final app = TintaNaploApp(initialSplashIconKey: initialSplashIconKey);
  runApp(
    isIOSPlatform
        ? app
        : lgw.LiquidGlassWidgets.wrap(
            theme: RealLiquidGlassTheme.themeData,
            child: app,
            brightnessResolver: Theme.maybeBrightnessOf,
          ),
  );
  if (!isIOSPlatform) {
    unawaited(TintaLiquidGlassManager.precache());
    unawaited(RealLiquidGlassTheme.detectHardwareTier());
  }
}

class TintaNaploApp extends StatefulWidget {
  final TokenStorageService? tokenStorage;
  final KretaClient? kretaClient;
  final String? initialSplashIconKey;

  const TintaNaploApp({
    super.key,
    this.tokenStorage,
    this.kretaClient,
    this.initialSplashIconKey,
  });

  @override
  State<TintaNaploApp> createState() => _TintaNaploAppState();
}

class _TintaNaploAppState extends State<TintaNaploApp>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final TokenStorageService _tokenStorage =
      widget.tokenStorage ?? const TokenStorageService();
  late final KretaClient _kretaClient =
      widget.kretaClient ?? KretaClient(storage: _tokenStorage);
  late final SettingsProvider _settingsProvider = SettingsProvider(
    storage: _tokenStorage,
  );
  late final ThemeProvider _themeProvider = ThemeProvider(_settingsProvider);
  late final CommuteProvider _commuteProvider =
      CommuteProvider(_settingsProvider);

  StoredSession? _session;
  DashboardData? _cachedDashboard;
  SchoolYearSchedule? _initialSchoolYearSchedule;
  Set<String>? _initialDismissedUnexcusedIds;
  bool? _initialWrappedBannerDismissed;
  UserProfilePrefs? _lastSyncedPrefs;
  int _lastObservedPrefsVersion = -1;
  UserProfilePrefs get _prefs => _settingsProvider.prefs;
  bool _isRestoringSession = true;
  bool _splashVisible = true;
  late String? _nativeSplashIconKey = widget.initialSplashIconKey;

  late final AnimationController _splashExitController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
  );
  late final CurvedAnimation _splashExitCurve = CurvedAnimation(
    parent: _splashExitController,
    curve: Curves.easeOutCubic,
  );
  late final Animation<double> _splashOpacity =
      Tween<double>(begin: 1.0, end: 0.0).animate(_splashExitCurve);

  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  final GlobalKey<ScaffoldMessengerState> _scaffoldMessengerKey =
      GlobalKey<ScaffoldMessengerState>();
  bool _isLoginWebViewOpen = false;
  bool _isHandlingWatchAuth = false;
  bool _pendingWatchAuthDuringRestore = false;
  int _accountSwitchGeneration = 0;
  bool _isSwitchingAccount = false;
  int _activeMainTabIndex = 0;
  DateTime? _lastWatchSyncFeedbackAt;
  Brightness? _lastAppliedOverlayBrightness;
  Timer? _predictiveBackResetTimer;

  /// Bumped on every state change so routes created via named navigation
  /// (e.g. `/login`) always render the up-to-date root content.
  final ValueNotifier<int> _rootRevision = ValueNotifier<int>(0);

  void _set(VoidCallback fn) {
    setState(fn);
    _rootRevision.value++;
  }

  Widget _rootRoute() => ValueListenableBuilder<int>(
        valueListenable: _rootRevision,
        builder: (_, __, ___) => _buildRootScreen(),
      );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _splashExitController.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted && _splashVisible) {
        _set(() => _splashVisible = false);
      }
    });
    _settingsProvider.addListener(_onProviderPrefsChanged);
    TokenStorageService.sessionNotifier.addListener(_onGlobalSessionChanged);
    _settingsProvider.onSwitchAccount = _handleSwitchAccount;
    _settingsProvider.onAddAccount = _handleAddAccount;
    _settingsProvider.onRemoveAccount = _handleRemoveAccount;
    if (isAndroidPlatform || isIOSPlatform) {
      HomeWidgetSyncService.instance.initialize();
      unawaited(
        KretaNotificationService.instance
            .syncBackgroundSchedule()
            .catchError((_) {}),
      );
    }
    if (isAndroidPlatform) {
      TokenStorageService.externalSessionFallbackLoader =
          WearSyncService.instance.loadCachedSessionFromNative;
      WearSyncService.instance.initialize(
        onWatchAuthRequested: () {
          unawaited(_handleWatchAuthRequested());
        },
        onSessionUpdatedFromWatch: (rotated) {
          unawaited(_ingestRotatedWatchSession(rotated));
        },
        onWatchChristmasModeChanged: (enabled) {
          if (mounted && _prefs.christmasModeEnabled != enabled) {
            unawaited(_settingsProvider.setChristmasMode(enabled));
          }
        },
      );
    }
    _restoreSavedSessionAndPrefs();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    // Immediately pause all snow/backdrop/shader tickers on inactive/paused so
    // Android's system app-exit transition stays locked at 120fps with zero
    // synchronous disk I/O or GPU contention.
    if (state == AppLifecycleState.resumed) {
      _predictiveBackResetTimer?.cancel();
      _predictiveBackResetTimer = null;
      TintaLiquidGlassManager.forceGlassRebindAndResume();
      return;
    }
    TintaLiquidGlassManager.setAppForeground(false);
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    _predictiveBackResetTimer?.cancel();
    _predictiveBackResetTimer = null;
    TintaLiquidGlassManager.setPredictiveBackActive(true);
    return super.handleStartBackGesture(backEvent);
  }

  @override
  void handleCancelBackGesture() {
    _predictiveBackResetTimer?.cancel();
    _predictiveBackResetTimer = null;
    TintaLiquidGlassManager.setPredictiveBackActive(false);
    super.handleCancelBackGesture();
  }

  @override
  void handleCommitBackGesture() {
    _predictiveBackResetTimer?.cancel();
    _predictiveBackResetTimer = null;
    if (_navigatorKey.currentState?.canPop() ?? false) {
      _predictiveBackResetTimer = Timer(
        const Duration(milliseconds: 360),
        () => TintaLiquidGlassManager.setPredictiveBackActive(false),
      );
    } else {
      TintaLiquidGlassManager.setAppForeground(false);
    }
    super.handleCommitBackGesture();
  }

  @override
  void didChangePlatformBrightness() {
    super.didChangePlatformBrightness();
    if (mounted && isIOSPlatform) {
      _set(() {});
    }
  }

  Future<void> _ingestRotatedWatchSession(StoredSession rotated) async {
    try {
      if (_prefs.demoModeEnabled) return;
      final current = _session ?? TokenStorageService.latestSession;
      if (current != null &&
          current.instituteCode.toLowerCase() !=
              rotated.instituteCode.toLowerCase()) {
        return;
      }
      if (current != null &&
          rotated.expiresAt.isBefore(current.expiresAt) &&
          rotated.refreshToken == current.refreshToken) {
        return;
      }
      await _tokenStorage.saveSession(rotated);
      await TokenStorageService.recordAuthEvent(
        caller: 'TintaNaploApp._ingestRotatedWatchSession',
        action: 'watch_rotated_session_ingested',
      );
      if (mounted) {
        _set(() => _session = rotated);
      }
    } catch (_) {}
  }

  void _onGlobalSessionChanged() {
    if (!mounted || _prefs.demoModeEnabled || _isSwitchingAccount) return;
    final next = TokenStorageService.sessionNotifier.value;
    if (next != null &&
        (next.accessToken != _session?.accessToken ||
            next.refreshToken != _session?.refreshToken ||
            next.expiresAt != _session?.expiresAt)) {
      _set(() => _session = next);
    }
  }

  void _onProviderPrefsChanged() {
    if (!mounted) return;
    final nextVer = _settingsProvider.prefsVersion;
    if (nextVer == _lastObservedPrefsVersion) return;
    _lastObservedPrefsVersion = nextVer;
    _set(() {});
  }

  @override
  void dispose() {
    _predictiveBackResetTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    TokenStorageService.sessionNotifier.removeListener(_onGlobalSessionChanged);
    if (isAndroidPlatform) {
      if (TokenStorageService.externalSessionFallbackLoader ==
          WearSyncService.instance.loadCachedSessionFromNative) {
        TokenStorageService.externalSessionFallbackLoader = null;
      }
      WearSyncService.instance.disposeListener();
    }
    _settingsProvider.removeListener(_onProviderPrefsChanged);
    _commuteProvider.dispose();
    _themeProvider.dispose();
    _settingsProvider.dispose();
    _splashExitCurve.dispose();
    _splashExitController.dispose();
    if (widget.kretaClient == null) {
      _kretaClient.close();
    }
    _rootRevision.dispose();
    super.dispose();
  }

  Future<({
    SchoolYearSchedule? schedule,
    Set<String>? dismissedUnexcusedIds,
    bool? wrappedBannerDismissed,
  })> _hydrateHomeStartupState({
    required StoredSession? session,
    required DashboardData? cache,
    required UserProfilePrefs prefs,
  }) async {
    if (session == null && !prefs.demoModeEnabled) {
      return (
        schedule: null,
        dismissedUnexcusedIds: null,
        wrappedBannerDismissed: null,
      );
    }
    final activeSession =
        session ?? DemoDataService.instance.buildDemoSession();
    final acctKey = TokenStorageService.accountKeyForSession(activeSession);
    final now = DateTime.now();

    final scheduleFuture = SchoolYearScheduleService.instance
        .loadCachedOrFallback(
          student: cache?.student,
          instituteCode: activeSession.instituteCode,
          nowOverride: now,
        )
        .timeout(
          const Duration(milliseconds: 250),
          onTimeout: () =>
              SchoolYearScheduleService.buildNationalHungarianSchedule(
            SchoolYearScheduleService.resolveSchoolYearStart(now),
          ),
        )
        .catchError(
          (_) => SchoolYearScheduleService.buildNationalHungarianSchedule(
            SchoolYearScheduleService.resolveSchoolYearStart(now),
          ),
        );

    final dismissedFuture = () async {
      try {
        final sp = await SharedPreferences.getInstance();
        return (sp.getStringList('dismissed_unexcused_omission_ids_$acctKey') ??
                const <String>[])
            .toSet();
      } catch (_) {
        return <String>{};
      }
    }();

    final wrappedFuture = () async {
      final period = TintaWrappedService.activeAutoBannerPeriod(now);
      if (period == null) return true;
      try {
        return await TintaWrappedService.isBannerDismissed(
          period: period,
          now: now,
          accountKey: acctKey,
        );
      } catch (_) {
        return false;
      }
    }();

    final funFactsFuture = (prefs.greetingSubtitleMode ==
                GreetingSubtitleMode.funFacts &&
            !prefs.minimalistModeEnabled &&
            !GreetingUtils.hasFunFactsLoaded)
        ? GreetingUtils.ensureFunFactsLoaded()
            .timeout(const Duration(milliseconds: 120), onTimeout: () => const [])
            .catchError((_) => const <String>[])
        : Future<void>.value();

    final hydrated = await Future.wait<Object?>([
      scheduleFuture,
      dismissedFuture,
      wrappedFuture,
      funFactsFuture,
    ]);
    return (
      schedule: hydrated[0] as SchoolYearSchedule?,
      dismissedUnexcusedIds: hydrated[1] as Set<String>?,
      wrappedBannerDismissed: hydrated[2] as bool?,
    );
  }

  Future<void> _restoreSavedSessionAndPrefs() async {
    StoredSession? restoredSession;
    UserProfilePrefs restoredPrefs = _settingsProvider.prefs;
    DashboardData? restoredCache;

    // 1. Load session, preferences, and active native launcher icon IN PARALLEL
    // so startup never stalls on sequential disk reads or slow network calls.
    final sessionFuture = () async {
      try {
        return await _tokenStorage.loadSession();
      } catch (e) {
        unawaited(
          TokenStorageService.recordAuthEvent(
            caller: 'TintaNaploApp._restoreSavedSessionAndPrefs',
            action: 'startup_load_session_error',
            errorSnippet: e.toString(),
          ),
        );
        return TokenStorageService.latestSession;
      }
    }();

    final prefsFuture = () async {
      try {
        return await _settingsProvider.load();
      } catch (_) {
        return _settingsProvider.prefs;
      }
    }();

    // Fire native active-icon lookup only if not already resolved before runApp().
    if (_nativeSplashIconKey == null || _nativeSplashIconKey!.isEmpty) {
      unawaited(
        DynamicIconService.getActiveAlias().then((alias) {
          if (alias != null && alias.trim().isNotEmpty && mounted) {
            _nativeSplashIconKey = alias.trim();
            if (_isRestoringSession) {
              _set(() {});
            }
          }
        }).catchError((_) {}),
      );
    }

    final results = await Future.wait<Object?>([
      sessionFuture,
      prefsFuture,
    ]);
    restoredSession = results[0] as StoredSession?;
    restoredPrefs = results[1] as UserProfilePrefs;
    if (!mounted) return;

    UserProfilePrefs.syncActiveGlobals(restoredPrefs);
    _lastSyncedPrefs = restoredPrefs;

    // 2. Load cached dashboard locally (never blocks on network; corrupted cache
    // must never drop session).
    try {
      if (restoredSession != null && !restoredPrefs.demoModeEnabled) {
        try {
          restoredCache =
              await _kretaClient.loadCachedDashboard(restoredSession);
        } catch (_) {
          restoredCache = null;
        }
        if (isAndroidPlatform) {
          unawaited(
            WearSyncService.instance
                .cacheSessionSnapshot(
                  session: restoredSession,
                  student: restoredCache?.student,
                  nickname: restoredPrefs.nickname,
                  recentGrades: restoredCache?.allGrades,
                  upcomingExams: restoredCache?.tests,
                )
                .catchError((_) => false),
          );
        }
      } else if (restoredPrefs.demoModeEnabled) {
        restoredCache = DemoDataService.instance.buildDashboardData();
      } else {
        unawaited(() async {
          if (await TokenStorageService.hadPreviousLogin()) {
            await TokenStorageService.recordLogoutReason(
              caller: 'TintaNaploApp._restoreSavedSessionAndPrefs',
              reason:
                  'Munkamenet nem található indításkor (korábbi bejelentkezés után)',
              errorBody: TokenStorageService.lastStorageReadError ??
                  'no_stored_session_found',
            );
          }
        }());
      }
    } catch (_) {}

    if (restoredSession != null) {
      final acctKey = TokenStorageService.accountKeyForSession(restoredSession);
      try {
        await _settingsProvider.setActiveAccountKey(acctKey);
      } catch (_) {}
      unawaited(
        _tokenStorage
            .loadSavedAccounts(activeFallback: restoredSession)
            .then(_settingsProvider.updateSavedAccounts)
            .catchError((_) {}),
      );
    }

    if (!mounted) return;
    final hydratedHome = await _hydrateHomeStartupState(
      session: restoredSession,
      cache: restoredCache,
      prefs: restoredPrefs,
    );
    if (!mounted) return;
    if (restoredCache != null) {
      _commuteProvider.setLessons(restoredCache.todaysLessons);
      if (restoredSession != null && restoredCache.student != null) {
        unawaited(
          _tokenStorage
              .upsertSavedAccount(
                restoredSession,
                studentName: restoredCache.student!.name,
                instituteName: restoredCache.student!.instituteName,
                setAsActive: false,
              )
              .then(_settingsProvider.updateSavedAccounts)
              .catchError((_) {}),
        );
      }
    }
    _set(() {
      _session = restoredSession;
      _cachedDashboard = restoredCache;
      _initialSchoolYearSchedule = hydratedHome.schedule;
      _initialDismissedUnexcusedIds = hydratedHome.dismissedUnexcusedIds;
      _initialWrappedBannerDismissed = hydratedHome.wrappedBannerDismissed;
      _isRestoringSession = false;
    });
    // Wait two frames so HomeScreen finishes initial layout and GPU rasterization
    // behind the opaque splash before starting the fade-out transition.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_checkPendingWatchAuthOnStartup());
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_splashVisible) return;
        if (!_splashExitController.isAnimating &&
            _splashExitController.status != AnimationStatus.completed) {
          unawaited(_splashExitController.forward(from: 0.0));
        }
      });
    });
  }

  Future<void> _checkPendingWatchAuthOnStartup() async {
    try {
      final pendingWatchAuth = _pendingWatchAuthDuringRestore ||
          await WearSyncService.instance.consumePendingWatchAuthRequest();
      _pendingWatchAuthDuringRestore = false;
      if (pendingWatchAuth && mounted) {
        await _handleWatchAuthRequested();
      }
    } catch (_) {}
  }

  void _showWatchSyncFeedback(String message) {
    final now = DateTime.now();
    if (_lastWatchSyncFeedbackAt != null &&
        now.difference(_lastWatchSyncFeedbackAt!).inMilliseconds < 2000) {
      return;
    }
    _lastWatchSyncFeedbackAt = now;
    final ctx = _navigatorKey.currentContext ?? _scaffoldMessengerKey.currentContext;
    if (ctx == null) return;
    TintaToast.info(
      ctx,
      message,
      overlayOverride: _navigatorKey.currentState?.overlay,
    );
  }

  Future<void> _handleWatchAuthRequested() async {
    if (!mounted) return;
    if (_isRestoringSession) {
      _pendingWatchAuthDuringRestore = true;
      return;
    }
    if (_isHandlingWatchAuth) return;
    _isHandlingWatchAuth = true;
    try {
      await WearSyncService.instance.consumePendingWatchAuthRequest();
      if (!mounted) return;
      final currentSession =
          await _tokenStorage.loadSession() ?? _session;
      if (!mounted) return;
      if (currentSession != null) {
        StoredSession active = currentSession;
        if (active.isExpired) {
          try {
            active = await _kretaClient.ensureValidSession(active);
            if (mounted) {
              _set(() => _session = active);
            }
          } on VerifiedInvalidGrantException catch (e) {
            // ZERO AUTO-KICK: never wipe tokens or kick the user out to LoginScreen!
            // Keep cached data intact, flag the non-destructive re-auth banner, and
            // offer in-place re-authentication.
            TokenStorageService.markReauthRequired(
              'A munkamenet lejárt óra szinkronizálás közben (HTTP ${e.httpStatusCode}).',
            );
            await TokenStorageService.recordAuthEvent(
              caller: 'TintaNaploApp._handleWatchAuthRequested',
              action: 'watch_sync_verified_invalid_grant_no_kick',
              httpStatus: e.httpStatusCode,
              errorSnippet: e.responseBody,
            );
            if (mounted) {
              await _openWatchRequestedLogin(preserveCache: true);
            }
            return;
          } catch (_) {
            // Keep existing session on transient offline or unverified errors;
            // never silently log out the phone user.
          }
        }
        final pushed = await WearSyncService.instance.syncSessionToWatch(
          session: active,
          student: _cachedDashboard?.student,
          nickname: _prefs.nickname,
          forceSync: true,
          recentGrades: _cachedDashboard?.allGrades,
          upcomingExams: _cachedDashboard?.tests,
        );
        if (pushed && mounted) {
          _showWatchSyncFeedback('Munkamenet szinkronizálva az órával');
        }
      } else {
        await _openWatchRequestedLogin();
      }
    } catch (_) {
      // Never propagate unhandled async exceptions from watch sync callbacks.
    } finally {
      _isHandlingWatchAuth = false;
    }
  }

  Future<void> _openWatchRequestedLogin({bool preserveCache = false}) async {
    final nav = _navigatorKey.currentState;
    if (nav == null || _isLoginWebViewOpen) return;
    await _launchWebViewLoginWithNavigator(
      nav,
      preserveCache: preserveCache,
    );
  }

  Future<void> _updatePrefs(UserProfilePrefs nextPrefs) async {
    final prevPrefs = _lastSyncedPrefs ?? _prefs;
    _lastSyncedPrefs = nextPrefs;
    final ctx = _navigatorKey.currentContext;
    final themeAccent = ctx != null ? Theme.of(ctx).colorScheme.primary : null;
    // Update reactive provider immediately + persist to SharedPreferences & SecureStorage.
    if (!identical(_settingsProvider.prefs, nextPrefs)) {
      await _settingsProvider.updatePrefs(nextPrefs);
    }
    if ((isAndroidPlatform || isIOSPlatform) &&
        (nextPrefs.appIconPreset != prevPrefs.appIconPreset ||
            nextPrefs.christmasModeEnabled != prevPrefs.christmasModeEnabled ||
            nextPrefs.fitymaModeEnabled != prevPrefs.fitymaModeEnabled)) {
      final iconMode =
          nextPrefs.christmasModeEnabled != prevPrefs.christmasModeEnabled
              ? (nextPrefs.christmasModeEnabled ? 'christmas_auto' : 'manual')
              : 'manual';
      unawaited(
        DynamicIconService.syncIconWithPrefs(
          nextPrefs,
          mode: iconMode,
        ).catchError((_) {}),
      );
    }
    final affectsWidgets = isAndroidPlatform &&
        (nextPrefs.seedColorValue != prevPrefs.seedColorValue ||
            nextPrefs.themeStyle != prevPrefs.themeStyle ||
            nextPrefs.uwuModeEnabled != prevPrefs.uwuModeEnabled ||
            nextPrefs.christmasModeEnabled != prevPrefs.christmasModeEnabled ||
            nextPrefs.liveActivityEnabled != prevPrefs.liveActivityEnabled ||
            nextPrefs.demoModeEnabled != prevPrefs.demoModeEnabled ||
            nextPrefs.hideCancelledLessons != prevPrefs.hideCancelledLessons ||
            !mapEquals(
              nextPrefs.subjectCustomNames,
              prevPrefs.subjectCustomNames,
            ) ||
            !mapEquals(
              nextPrefs.teacherCustomNames,
              prevPrefs.teacherCustomNames,
            ));
    if (affectsWidgets) {
      unawaited(
        HomeWidgetSyncService.instance
            .syncPreferencesWithCachedLessons(
              prefs: nextPrefs,
              themeAccent: themeAccent,
            )
            .catchError((_) => false),
      );
    }
  }

  Future<void> _launchWebViewLogin(BuildContext navContext) async {
    await _launchWebViewLoginWithNavigator(Navigator.of(navContext));
  }

  Future<StoredSession?> _handleReauthenticateInPlace(
    BuildContext navContext,
  ) async {
    return _launchWebViewLoginWithNavigator(
      Navigator.of(navContext),
      preserveCache: true,
    );
  }

  Future<StoredSession?> _launchWebViewLoginWithNavigator(
    NavigatorState navigator, {
    bool preserveCache = false,
  }) async {
    if (_isLoginWebViewOpen) return null;
    _isLoginWebViewOpen = true;
    try {
      final session = await navigator.push<StoredSession>(
        MaterialPageRoute(
          builder: (_) => WebViewLoginScreen(
            kretaClient: _kretaClient,
            initialInstituteCode: preserveCache ? _session?.instituteCode : null,
            initialUsername: preserveCache ? _session?.userName : null,
          ),
        ),
      );

      if (session != null && mounted) {
        TokenStorageService.clearReauthRequired();
        await TokenStorageService.recordAuthEvent(
          caller: 'TintaNaploApp._launchWebViewLoginWithNavigator',
          action: preserveCache ? 'in_place_reauth_succeeded' : 'login_succeeded',
        );
        final savedList = await _tokenStorage.upsertSavedAccount(
          session,
          setAsActive: true,
        );
        final acctKey = TokenStorageService.accountKeyForSession(session);
        await _settingsProvider.setActiveAccountKey(acctKey);
        _settingsProvider.updateSavedAccounts(savedList);
        _kretaClient.clearLocalState();
        final cached = preserveCache
            ? _cachedDashboard
            : await _kretaClient.loadCachedDashboard(session);
        if (!mounted) return session;
        _set(() {
          _session = session;
          _cachedDashboard = cached;
          if (!preserveCache) {
            _initialSchoolYearSchedule = null;
            _initialDismissedUnexcusedIds = null;
            _initialWrappedBannerDismissed = null;
          }
        });
        if (isAndroidPlatform) {
          unawaited(
            WearSyncService.instance
                .syncSessionToWatch(
                  session: session,
                  student: _cachedDashboard?.student,
                  nickname: _prefs.nickname,
                  forceSync: true,
                  recentGrades: _cachedDashboard?.allGrades,
                  upcomingExams: _cachedDashboard?.tests,
                )
                .then((pushed) {
                  if (pushed && mounted) {
                    _showWatchSyncFeedback('Munkamenet elküldve az órára');
                  }
                })
                .catchError((_) {}),
          );
        }
      }
      return session;
    } finally {
      _isLoginWebViewOpen = false;
    }
  }

  /// Switches immediately to another saved KRÉTA account with per-account
  /// cache, widget, Wear OS, and notification isolation, guarded by a
  /// monotonic [_accountSwitchGeneration] token so rapid consecutive switches
  /// never mix avatars, nicknames, or stale cached dashboards.
  Future<void> _handleSwitchAccount(String accountKey) async {
    final switchGen = ++_accountSwitchGeneration;
    _isSwitchingAccount = true;
    try {
      final switched = await _tokenStorage.switchActiveAccount(
        accountKey,
        notifySession: false,
      );
      if (switched == null || !mounted || switchGen != _accountSwitchGeneration) {
        return;
      }
      TokenStorageService.clearReauthRequired();
      _kretaClient.clearLocalState();
      await _settingsProvider.setActiveAccountKey(accountKey);
      if (!mounted || switchGen != _accountSwitchGeneration) return;

      final saved =
          await _tokenStorage.loadSavedAccounts(activeFallback: switched);
      if (!mounted || switchGen != _accountSwitchGeneration) return;
      _settingsProvider.updateSavedAccounts(saved);

      DashboardData? cached;
      try {
        cached = await _kretaClient.loadCachedDashboard(switched);
      } catch (_) {}
      if (!mounted || switchGen != _accountSwitchGeneration) return;

      final activeNick = _prefs.nicknameForAccount(accountKey);
      if (isAndroidPlatform) {
        HomeWidgetSyncService.instance.clearMemoryCache();
        if (cached != null) {
          unawaited(
            HomeWidgetSyncService.instance
                .syncFromLessons(cached.todaysLessons, prefs: _prefs)
                .catchError((_) => false),
          );
          unawaited(
            HomeWidgetSyncService.instance
                .syncHomeworks(
                  homeworks: cached.homeworks,
                  completedHomeworkIds: _settingsProvider.completedHomeworkIds,
                  prefs: _prefs,
                )
                .catchError((_) => false),
          );
        }
        unawaited(
          WearSyncService.instance
              .syncSessionToWatch(
                session: switched,
                student: cached?.student,
                nickname: activeNick,
                forceSync: true,
                recentGrades: cached?.allGrades,
                upcomingExams: cached?.tests,
              )
              .catchError((_) => false),
        );
      }
      if (!mounted || switchGen != _accountSwitchGeneration) return;
      final hydratedHome = await _hydrateHomeStartupState(
        session: switched,
        cache: cached,
        prefs: _prefs,
      );
      if (!mounted || switchGen != _accountSwitchGeneration) return;
      _set(() {
        _session = switched;
        _cachedDashboard = cached;
        _initialSchoolYearSchedule = hydratedHome.schedule;
        _initialDismissedUnexcusedIds = hydratedHome.dismissedUnexcusedIds;
        _initialWrappedBannerDismissed = hydratedHome.wrappedBannerDismissed;
      });
      TokenStorageService.sessionNotifier.value = switched;
      _navigatorKey.currentState?.popUntil((route) => route.isFirst);
    } finally {
      if (switchGen == _accountSwitchGeneration) {
        _isSwitchingAccount = false;
      }
    }
  }

  /// Launches a clean WebView login flow to add an additional KRÉTA account.
  Future<void> _handleAddAccount() async {
    final navigator = _navigatorKey.currentState;
    if (navigator == null) return;
    await _launchWebViewLoginWithNavigator(navigator, preserveCache: false);
    if (mounted) {
      _navigatorKey.currentState?.popUntil((route) => route.isFirst);
    }
  }

  /// Removes a single saved KRÉTA account and its isolated cache/snapshot.
  /// If another account remains, switches to it seamlessly; otherwise logs out.
  Future<void> _handleRemoveAccount(String accountKey) async {
    final currentKey = _session != null
        ? TokenStorageService.accountKeyForSession(_session)
        : null;
    final nextSession = await _tokenStorage.removeSavedAccount(
      accountKey,
      currentActiveKey: currentKey,
    );
    final remaining = await _tokenStorage.loadSavedAccounts();
    _settingsProvider.updateSavedAccounts(remaining);
    if (nextSession == null) {
      await _handleLogout();
      return;
    }
    if (currentKey == accountKey) {
      await _handleSwitchAccount(
        TokenStorageService.accountKeyForSession(nextSession),
      );
    }
  }

  /// Explicit user-initiated logout (ONLY called from the "Kijelentkezés" button).
  Future<void> _handleLogout() async {
    final previousSession = _session;
    if (previousSession != null) {
      final prevKey = TokenStorageService.accountKeyForSession(previousSession);
      final remaining = await _tokenStorage.removeSavedAccount(
        prevKey,
        currentActiveKey: prevKey,
      );
      final updatedList = await _tokenStorage.loadSavedAccounts();
      _settingsProvider.updateSavedAccounts(updatedList);
      if (remaining != null) {
        await _handleSwitchAccount(
          TokenStorageService.accountKeyForSession(remaining),
        );
        return;
      }
    }
    try {
      if (previousSession != null) {
        await _tokenStorage.clearDashboardCache(
          TokenStorageService.accountKeyForSession(previousSession),
        );
      }
    } catch (_) {}
    try {
      await _tokenStorage.clearSession(
        caller: 'TintaNaploApp._handleLogout',
        reason: 'Felhasználói kijelentkezés',
        isUserInitiated: true,
      );
    } catch (_) {}
    if (_prefs.demoModeEnabled) {
      try {
        await _settingsProvider.updatePrefs(
          _prefs.withExtra('demoModeEnabled', false),
        );
      } catch (_) {}
    }
    _kretaClient.clearLocalState();
    if (isAndroidPlatform) {
      HomeWidgetSyncService.instance.clearMemoryCache();
      unawaited(
        WearSyncService.instance.clearWatchSession().catchError((_) => false),
      );
    }
    if (!mounted) return;
    _set(() {
      _session = null;
      _cachedDashboard = null;
      _initialSchoolYearSchedule = null;
      _initialDismissedUnexcusedIds = null;
      _initialWrappedBannerDismissed = null;
    });
    _navigatorKey.currentState?.popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    return AppProvidersScope(
      settings: _settingsProvider,
      theme: _themeProvider,
      commute: _commuteProvider,
      child: ListenableBuilder(
        listenable: Listenable.merge([_settingsProvider, _themeProvider]),
        builder: (context, _) {
          return DynamicColorBuilder(
            builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
              final effectivePrefs = _prefs.effectiveForPlatform();
              final isLight = effectivePrefs.themeStyle == AppThemeStyle.light;
              final activeTheme = OledTheme.buildTheme(
                prefs: effectivePrefs,
                dynamicScheme: isIOSPlatform
                    ? null
                    : (isLight ? lightDynamic : darkDynamic),
                platformBrightness: MediaQuery.platformBrightnessOf(context),
              );
              final isShowingLoginScreen = !_isRestoringSession &&
                  _session == null &&
                  !effectivePrefs.demoModeEnabled;
              final effectiveOverlayBrightness = isShowingLoginScreen
                  ? Brightness.dark
                  : activeTheme.brightness;
              final overlayStyle = OledTheme.systemOverlayStyleForBrightness(
                effectiveOverlayBrightness,
              );
              if (_lastAppliedOverlayBrightness != effectiveOverlayBrightness) {
                _lastAppliedOverlayBrightness = effectiveOverlayBrightness;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) {
                    SystemChrome.setSystemUIOverlayStyle(overlayStyle);
                  }
                });
              }

              final activeIsLight = activeTheme.brightness == Brightness.light;
              return MaterialApp(
                navigatorKey: _navigatorKey,
                scaffoldMessengerKey: _scaffoldMessengerKey,
                navigatorObservers: <NavigatorObserver>[appRouteObserver],
                title: uwu('Tinta Napló'),
                debugShowCheckedModeBanner: false,
                theme: activeTheme,
                darkTheme: activeTheme,
                themeMode: activeIsLight ? ThemeMode.light : ThemeMode.dark,
                themeAnimationDuration: Duration.zero,
                themeAnimationStyle: AnimationStyle.noAnimation,
                builder: (context, child) {
                  return ValueListenableBuilder<bool>(
                    valueListenable: TintaLiquidGlassManager.appForeground,
                    child: AnnotatedRegion<SystemUiOverlayStyle>(
                      value: overlayStyle,
                      child: child ?? const SizedBox.shrink(),
                    ),
                    builder: (_, isForeground, innerChild) {
                      return TickerMode(
                        enabled: isForeground,
                        child: innerChild!,
                      );
                    },
                  );
                },
                home: _rootRoute(),
                routes: {'/login': (_) => _rootRoute()},
              );
            },
          );
        },
      ),
    );
  }

  AppIconPresetInfo _resolveSplashIconPreset() {
    final nativeKey = _nativeSplashIconKey;
    if (nativeKey != null &&
        nativeKey.isNotEmpty &&
        nativeKey != 'default' &&
        nativeKey != '.MainActivityNormal' &&
        nativeKey != 'MainActivityNormal') {
      return AppIconPresetInfo.fromId(nativeKey);
    }
    if (!_isRestoringSession ||
        _prefs.christmasModeEnabled ||
        _prefs.fitymaModeEnabled ||
        _prefs.appIconPreset != 'default') {
      return AppIconPresetInfo.resolve(_prefs);
    }
    final globalId = UserProfilePrefs.activeResolvedAppIconId;
    if (globalId.isNotEmpty && globalId != 'icon_normal') {
      return AppIconPresetInfo.fromId(globalId);
    }
    return AppIconPresetInfo.resolve(_prefs);
  }

  Widget _buildAdaptiveSplashView() {
    final preset = _resolveSplashIconPreset();
    return Scaffold(
      key: const ValueKey<String>('tinta-adaptive-splash'),
      backgroundColor: const Color(0xFF000000),
      body: Center(
        child: Container(
          key: ValueKey<String>('tinta-splash-icon-${preset.id}'),
          width: 108,
          height: 108,
          decoration: BoxDecoration(
            color: preset.backgroundColor,
            borderRadius: BorderRadius.circular(28),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: Image.asset(
              preset.assetPath,
              width: 108,
              height: 108,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              filterQuality: FilterQuality.medium,
              errorBuilder: (_, __, ___) => Icon(
                preset.icon,
                color: preset.primaryColor,
                size: 48,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRootScreen() {
    if (_isRestoringSession) {
      return _buildAdaptiveSplashView();
    }

    final Widget mainContent;
    if (_session != null || _prefs.demoModeEnabled) {
      final activeSession =
          _session ?? DemoDataService.instance.buildDemoSession();
      final activeAccountKey =
          TokenStorageService.accountKeyForSession(activeSession);
      mainContent = AnimatedSwitcher(
        key: const ValueKey<String>('root-account-transition-switcher'),
        duration: const Duration(milliseconds: 340),
        reverseDuration: const Duration(milliseconds: 240),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) {
          return AnimatedBuilder(
            animation: animation,
            child: child,
            builder: (_, innerChild) {
              // Keep zero Opacity/Transform wrapper when idle (Impeller safe).
              if (animation.status == AnimationStatus.completed) {
                return innerChild!;
              }
              final t = Curves.easeOutCubic.transform(
                animation.value.clamp(0.0, 1.0),
              );
              final scale = 0.965 + 0.035 * t;
              final dx = (1.0 - t) * 18.0;
              return Opacity(
                opacity: t,
                child: Transform.translate(
                  offset: Offset(dx, 0),
                  child: Transform.scale(
                    scale: scale,
                    child: innerChild,
                  ),
                ),
              );
            },
          );
        },
        child: Builder(
          key: ValueKey<String>('root-acct-$activeAccountKey'),
          builder: (navContext) {
            return HomeScreen(
              key: ValueKey<String>('home-acct-$activeAccountKey'),
              initialSession: activeSession,
              initialCachedData: _cachedDashboard,
              initialSchoolYearSchedule: _initialSchoolYearSchedule,
              initialDismissedUnexcusedIds: _initialDismissedUnexcusedIds,
              initialWrappedBannerDismissed: _initialWrappedBannerDismissed,
              kretaClient: _kretaClient,
              prefs: _prefs,
              initialTabIndex: _activeMainTabIndex,
              onTabChanged: (idx) => _activeMainTabIndex = idx,
              onPrefsChanged: _updatePrefs,
              onLogout: _handleLogout,
              onReauthenticate: () => _handleReauthenticateInPlace(navContext),
            );
          },
        ),
      );
    } else {
      mainContent = Builder(
        builder: (navContext) {
          return LoginScreen(
            prefs: _prefs,
            onLaunchWebAuth: () => _launchWebViewLogin(navContext),
            onEnterDemoMode: () {
              final next = _prefs.withDemoMode(true);
              _updatePrefs(next);
            },
          );
        },
      );
    }

    if (!_splashVisible) {
      return mainContent;
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(child: mainContent),
        IgnorePointer(
          child: RepaintBoundary(
            child: FadeTransition(
              opacity: _splashOpacity,
              child: _buildAdaptiveSplashView(),
            ),
          ),
        ),
      ],
    );
  }
}
