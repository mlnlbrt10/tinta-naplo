import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/dynamic_icon_service.dart';
import '../services/home_widget_sync_service.dart';
import '../services/homework_reminder_service.dart';
import '../services/menetrend_service.dart';
import '../services/token_storage_service.dart';
import '../services/wear_sync_service.dart';
import '../theme/oled_theme.dart';
import '../utils/mommy_helper.dart';
import '../utils/platform_support.dart';

/// Reactive controller managing [UserProfilePrefs] with synchronous listener
/// notification and immediate `SharedPreferences` + serialized secure storage
/// persistence.
class SettingsProvider extends ChangeNotifier {
  static const String completedHomeworkPrefsKey = 'completed_homework_ids_v1';
  static const String acknowledgedGradesPrefsKey = 'acknowledged_grade_ids_v1';
  static const String acknowledgedGradesInitPrefsKey =
      'acknowledged_grades_initialized_v1';

  final TokenStorageService _storage;
  UserProfilePrefs _prefs;
  String _activeAccountKey = 'default';
  int _accountSwitchGeneration = 0;

  int get accountSwitchGeneration => _accountSwitchGeneration;
  List<SavedKretaAccount> _savedAccounts = const <SavedKretaAccount>[];
  Future<void> Function(String accountKey)? onSwitchAccount;
  Future<void> Function()? onAddAccount;
  Future<void> Function(String accountKey)? onRemoveAccount;
  Set<String> _completedHomeworkIds;
  Set<String> _acknowledgedGradeIds = <String>{};
  Set<String> _glowingGradeIds = <String>{};
  int _prefsVersion = 0;
  int _completedHomeworkVersion = 0;
  bool _acknowledgedGradesInitialized = false;
  bool _gradePrefsLoaded = false;
  Future<void>? _gradePrefsLoadFuture;
  Future<void> _saveQueue = Future<void>.value();

  SettingsProvider({
    UserProfilePrefs initialPrefs = const UserProfilePrefs(),
    Set<String> initialCompletedHomeworkIds = const <String>{},
    TokenStorageService? storage,
  })  : _prefs = initialPrefs.effectiveForPlatform(),
        _completedHomeworkIds = Set<String>.from(initialCompletedHomeworkIds),
        _storage = storage ?? const TokenStorageService() {
    UserProfilePrefs.syncActiveGlobals(_prefs);
    _gradePrefsLoadFuture = _loadGradeGlowStateFromPrefs();
  }

  UserProfilePrefs get prefs => _prefs.effectiveForPlatform();
  int get prefsVersion => _prefsVersion;
  int get completedHomeworkVersion => _completedHomeworkVersion;
  bool get demoModeEnabled => prefs.demoModeEnabled;
  bool get minimalistModeEnabled => prefs.minimalistModeEnabled;
  bool get funGreetingsEnabled => prefs.funGreetingsEnabled;
  bool get christmasModeEnabled => prefs.christmasModeEnabled;
  String get activeAppIconAsset => prefs.activeAppIconAsset;
  Set<String> get completedHomeworkIds =>
      Set<String>.unmodifiable(_completedHomeworkIds);
  Set<String> get glowingGradeIds => Set<String>.unmodifiable(_glowingGradeIds);

  static String gradeGlowKey(Grade grade) {
    final trimmed = grade.uid.trim();
    if (trimmed.isNotEmpty) return trimmed;
    final subj =
        grade.subject.uid.isNotEmpty ? grade.subject.uid : grade.subject.name;
    return '${subj}_${grade.recordedAt.toUtc().toIso8601String()}_${grade.numericValue ?? grade.strValue}';
  }

  bool isGradeGlowing(Grade grade) =>
      _glowingGradeIds.contains(gradeGlowKey(grade));

  bool hasGlowingGradesForSubject(Iterable<Grade> subjectGrades) {
    if (_glowingGradeIds.isEmpty) return false;
    for (final g in subjectGrades) {
      if (_glowingGradeIds.contains(gradeGlowKey(g))) return true;
    }
    return false;
  }

  static Future<SharedPreferences?> _safePrefs() async {
    try {
      return await SharedPreferences.getInstance()
          .then<SharedPreferences?>((sp) => sp)
          .timeout(
            const Duration(milliseconds: 800),
            onTimeout: () => null,
          );
    } catch (_) {
      return null;
    }
  }

  bool _disposed = false;

  void _safeNotifyListeners() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  String get _scopedHomeworkKey => _activeAccountKey == 'default'
      ? completedHomeworkPrefsKey
      : '${completedHomeworkPrefsKey}_$_activeAccountKey';

  String get _scopedAckGradesKey => _activeAccountKey == 'default'
      ? acknowledgedGradesPrefsKey
      : '${acknowledgedGradesPrefsKey}_$_activeAccountKey';

  String get _scopedAckGradesInitKey => _activeAccountKey == 'default'
      ? acknowledgedGradesInitPrefsKey
      : '${acknowledgedGradesInitPrefsKey}_$_activeAccountKey';

  Future<void> _loadGradeGlowStateFromPrefs() async {
    if (_gradePrefsLoaded) return;
    try {
      final sp = await _safePrefs();
      if (sp == null) return;
      final initialized = sp.getBool(_scopedAckGradesInitKey) ?? false;
      final list = sp.getStringList(_scopedAckGradesKey);
      _acknowledgedGradesInitialized = initialized;
      if (list != null) {
        _acknowledgedGradeIds =
            list.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet();
      }
      _gradePrefsLoaded = true;
    } catch (_) {
      // Keep safe in-memory fallback when SharedPreferences isn't available.
    }
  }

  Future<void> _saveAcknowledgedGradeIdsToPrefs(
    Set<String> ids, {
    String? ackKey,
    String? initKey,
  }) async {
    try {
      final sp = await _safePrefs();
      if (sp == null) return;
      final sorted = ids.toList()..sort();
      await sp.setStringList(ackKey ?? _scopedAckGradesKey, sorted);
      await sp.setBool(initKey ?? _scopedAckGradesInitKey, true);
    } catch (_) {}
  }

  /// Registers [grades] for first-seen glow tracking:
  /// - First launch: initializes baseline with all existing IDs (no glow).
  /// - Subsequent syncs/launches: any unseen ID glows in-memory during this
  ///   session AND is persisted immediately so future launches won't re-glow.
  Future<void> ingestGrades(Iterable<Grade> grades) async {
    await (_gradePrefsLoadFuture ??= _loadGradeGlowStateFromPrefs());
    final incomingKeys =
        grades.map(gradeGlowKey).where((k) => k.isNotEmpty).toSet();
    if (incomingKeys.isEmpty) return;

    final capturedAckKey = _scopedAckGradesKey;
    final capturedInitKey = _scopedAckGradesInitKey;

    if (!_acknowledgedGradesInitialized) {
      _acknowledgedGradesInitialized = true;
      _acknowledgedGradeIds = Set<String>.from(incomingKeys);
      final snapshot = Set<String>.from(_acknowledgedGradeIds);
      _saveQueue = _saveQueue
          .then(
            (_) => _saveAcknowledgedGradeIdsToPrefs(
              snapshot,
              ackKey: capturedAckKey,
              initKey: capturedInitKey,
            ),
          )
          .catchError((_) {});
      return;
    }

    final newlySeen = incomingKeys.difference(_acknowledgedGradeIds);
    if (newlySeen.isEmpty) return;

    _acknowledgedGradeIds = <String>{..._acknowledgedGradeIds, ...newlySeen};
    _glowingGradeIds = <String>{..._glowingGradeIds, ...newlySeen};
    _safeNotifyListeners();

    final snapshot = Set<String>.from(_acknowledgedGradeIds);
    _saveQueue = _saveQueue
        .then(
          (_) => _saveAcknowledgedGradeIdsToPrefs(
            snapshot,
            ackKey: capturedAckKey,
            initKey: capturedInitKey,
          ),
        )
        .catchError((_) {});
  }

  void dismissGradeGlow(Grade grade) => dismissGradeGlowById(gradeGlowKey(grade));

  void dismissGradeGlowById(String gradeKey) {
    final trimmed = gradeKey.trim();
    if (trimmed.isEmpty || !_glowingGradeIds.contains(trimmed)) return;
    final next = Set<String>.from(_glowingGradeIds)..remove(trimmed);
    _glowingGradeIds = next;
    notifyListeners();
  }

  void clearAllGradeGlows() {
    if (_glowingGradeIds.isEmpty) return;
    _glowingGradeIds = <String>{};
    notifyListeners();
  }

  /// Resets the first-seen grade acknowledgment baseline in local storage and
  /// memory so newly synced (or optional [previewGrades]) will highlight cleanly.
  Future<void> resetGradeGlowBaseline({Iterable<Grade>? previewGrades}) async {
    _acknowledgedGradeIds = <String>{};
    _acknowledgedGradesInitialized = false;
    _glowingGradeIds = previewGrades != null
        ? previewGrades.map(gradeGlowKey).where((k) => k.isNotEmpty).toSet()
        : <String>{};
    notifyListeners();

    final capturedAckKey = _scopedAckGradesKey;
    final capturedInitKey = _scopedAckGradesInitKey;
    final queued = _saveQueue.then((_) async {
      final sp = await _safePrefs();
      if (sp == null) return;
      await sp.remove(capturedAckKey);
      await sp.remove(capturedInitKey);
    }).catchError((_) {});
    _saveQueue = queued;
    await queued;
  }

  static String homeworkCompletionKey(Homework homework) {
    final uid = homework.uid.trim();
    if (uid.isNotEmpty) return uid;
    return '${homework.subject.uid}_${homework.dueDate.toUtc().toIso8601String()}_${homework.description.hashCode}';
  }

  static Future<Set<String>> loadCompletedHomeworkIdsFromPrefs({
    String prefsKey = completedHomeworkPrefsKey,
  }) async {
    try {
      final sp = await _safePrefs();
      if (sp == null) return <String>{};
      final list = sp.getStringList(prefsKey);
      if (list == null) return <String>{};
      return list.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet();
    } catch (_) {
      return <String>{};
    }
  }

  static Future<void> saveCompletedHomeworkIdsToPrefs(
    Set<String> ids, {
    String prefsKey = completedHomeworkPrefsKey,
  }) async {
    try {
      final sp = await _safePrefs();
      if (sp == null) return;
      final sorted = ids.toList()..sort();
      await sp.setStringList(prefsKey, sorted);
    } catch (_) {}
  }

  bool isHomeworkCompleted(Homework homework) =>
      _completedHomeworkIds.contains(homeworkCompletionKey(homework));

  bool isHomeworkKeyCompleted(String rawKey) {
    final key = rawKey.trim();
    return key.isNotEmpty && _completedHomeworkIds.contains(key);
  }

  /// Loads persisted preferences from [TokenStorageService] (`SharedPreferences`
  /// primary mirror with `FlutterSecureStorage` migration fallback), applying
  /// December seasonal Christmas Mode defaults unless the user explicitly opted
  /// out.
  Future<UserProfilePrefs> load({DateTime? now}) async {
    final loaded = await _storage.loadProfilePrefs();
    final completed = await loadCompletedHomeworkIdsFromPrefs(
      prefsKey: _scopedHomeworkKey,
    );
    await (_gradePrefsLoadFuture ??= _loadGradeGlowStateFromPrefs());
    if (_disposed) return loaded;
    final seasonal = loaded.applySeasonalChristmasDefault(now: now);
    final normalizedLoaded = seasonal.effectiveForPlatform();
    _prefs = normalizedLoaded;
    _prefsVersion++;
    if (completed.isNotEmpty) {
      _completedHomeworkIds = completed;
      _completedHomeworkVersion++;
    }
    UserProfilePrefs.syncActiveGlobals(normalizedLoaded);
    _safeNotifyListeners();
    return normalizedLoaded;
  }

  /// Toggles the experimental `liquid_glass_renderer` optical refraction
  /// fragment shader (`ui.ImageFilter.shader`) on floating chrome.
  List<SavedKretaAccount> get savedAccounts => _savedAccounts;
  String get activeAccountKey => _activeAccountKey;

  void updateSavedAccounts(List<SavedKretaAccount> accounts) {
    _savedAccounts = List<SavedKretaAccount>.unmodifiable(accounts);
    _safeNotifyListeners();
  }

  /// Switches per-account scoped state (completed homeworks, first-seen grade
  /// glow baseline, and isolated nickname/avatar photo) cleanly when switching
  /// between saved KRÉTA accounts.
  Future<void> setActiveAccountKey(String accountKey) async {
    final normalized =
        accountKey.trim().isEmpty ? 'default' : accountKey.trim();
    final switchGen = ++_accountSwitchGeneration;
    final wasAlreadyActive = _activeAccountKey == normalized;
    _activeAccountKey = normalized;

    final prevHadMigrated = _prefs.extras['accountProfileMigrated'] == true;
    final scopedPrefs =
        _prefs.scopedForAccount(normalized).effectiveForPlatform();
    final profileChanged = scopedPrefs.nickname != _prefs.nickname ||
        scopedPrefs.customPhotoPath != _prefs.customPhotoPath ||
        scopedPrefs.extras['_scopedAccountKey'] !=
            _prefs.extras['_scopedAccountKey'] ||
        !prevHadMigrated;
    if (profileChanged) {
      _prefs = scopedPrefs;
      _prefsVersion++;
      UserProfilePrefs.syncActiveGlobals(scopedPrefs);
      if (!prevHadMigrated) {
        final queued = _saveQueue.then((_) async {
          await _storage.saveProfilePrefs(scopedPrefs);
        }).catchError((_) {});
        _saveQueue = queued;
      }
    }

    if (wasAlreadyActive) {
      if (profileChanged) _safeNotifyListeners();
      return;
    }

    _glowingGradeIds = <String>{};
    _gradePrefsLoaded = false;
    _gradePrefsLoadFuture = null;
    _safeNotifyListeners();
    try {
      final sp = await _safePrefs();
      // Discard stale async disk reads if a newer account switch superseded us.
      if (switchGen != _accountSwitchGeneration) return;
      if (sp != null) {
        _completedHomeworkIds =
            (sp.getStringList(_scopedHomeworkKey) ?? const <String>[])
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toSet();
        _acknowledgedGradeIds =
            (sp.getStringList(_scopedAckGradesKey) ?? const <String>[])
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toSet();
        _acknowledgedGradesInitialized =
            sp.getBool(_scopedAckGradesInitKey) ?? false;
        _gradePrefsLoaded = true;
        _gradePrefsLoadFuture = Future<void>.value();
        _completedHomeworkVersion++;
      }
    } catch (_) {}
    if (switchGen != _accountSwitchGeneration) return;
    _safeNotifyListeners();
  }

  Future<void> setDevRealLiquidGlassEnabled(bool enabled) async {
    final effectiveEnabled = isIOSPlatform ? false : enabled;
    final next = prefs.withDevRealLiquidGlassEnabled(effectiveEnabled);
    await updatePrefs(next);
  }

  /// Toggles Developer Options "Mommy mód" (mutually exclusive with UwU mód).
  Future<void> setDevMommyModeEnabled(bool enabled) async {
    final next = prefs.withDevMommyModeEnabled(enabled);
    await updatePrefs(next);
  }

  /// Unlocks or re-locks Mommy mód behind the SHA-256 PIN gate and persists the
  /// standalone `mommy_mode_unlocked` flag in [SharedPreferences].
  Future<void> setMommyModeUnlocked(bool unlocked) async {
    final next = prefs.withMommyModeUnlocked(unlocked);
    await updatePrefs(next);
    await TokenStorageService.saveMommyModeUnlocked(unlocked);
  }

  /// Updates the active Mommy mód intensity tier (`Alap` vs `Explicit mommy 18+`).
  Future<void> setDevMommyModeTier(
    MommyModeTier tier, {
    bool ageConfirmed = false,
  }) async {
    final next = prefs.withDevMommyModeTier(tier, ageConfirmed: ageConfirmed);
    await updatePrefs(next);
  }

  /// Toggles Developer Options compact swipeable home card stack.
  Future<void> setDevStackedHomeTilesEnabled(bool enabled) async {
    final next = prefs.withDevStackedHomeTilesEnabled(enabled);
    await updatePrefs(next);
  }

  /// Toggles Christmas Mode on or off, persists the explicit user choice so
  /// seasonal December auto-enable never overrides an explicit opt-out, and
  /// automatically switches/restores the native app icon.
  Future<void> setChristmasMode(bool enabled) async {
    final next = prefs.withChristmasMode(enabled, userExplicit: true);
    await updatePrefs(next);
    unawaited(
      DynamicIconService.syncIconWithPrefs(
        next,
        mode: enabled ? 'christmas_auto' : 'manual',
      ).catchError((_) {}),
    );
    unawaited(
      WearSyncService.instance
          .syncChristmasModeToWatch(enabled)
          .catchError((_) => false),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// Synchronously toggles a homework completion key, notifies listeners
  /// right away, and persists `completedHomeworkIds` to `SharedPreferences`.
  Future<void> setHomeworkKeyCompleted(String rawKey, bool completed) {
    final key = rawKey.trim();
    if (key.isEmpty) return Future<void>.value();
    final next = Set<String>.from(_completedHomeworkIds);
    final changed = completed ? next.add(key) : next.remove(key);
    if (!changed) return Future<void>.value();

    _completedHomeworkIds = next;
    _completedHomeworkVersion++;
    notifyListeners();

    final capturedHwKey = _scopedHomeworkKey;
    final capturedAcctKey = _activeAccountKey;
    final queued = _saveQueue.then((_) async {
      await saveCompletedHomeworkIdsToPrefs(next, prefsKey: capturedHwKey);
      await HomeworkReminderService.instance.resyncWithCachedData(
        completedHomeworkIds: next,
        prefsOverride: _prefs,
        accountKeyOverride: capturedAcctKey,
      );
      await HomeWidgetSyncService.instance.resyncHomeworksWithCompletedIds(
        next,
        prefsOverride: _prefs,
      );
    }).catchError((_) {});
    _saveQueue = queued;
    return queued;
  }

  Future<bool> toggleHomeworkKeyCompleted(String rawKey) async {
    final key = rawKey.trim();
    if (key.isEmpty) return false;
    final nextState = !_completedHomeworkIds.contains(key);
    await setHomeworkKeyCompleted(key, nextState);
    return nextState;
  }

  Future<void> setHomeworkCompleted(Homework homework, bool completed) =>
      setHomeworkKeyCompleted(homeworkCompletionKey(homework), completed);

  Future<bool> toggleHomeworkCompleted(Homework homework) =>
      toggleHomeworkKeyCompleted(homeworkCompletionKey(homework));

  /// Marks all provided [homeworks] as completed in one batch and persists.
  Future<void> markAllHomeworksCompleted(Iterable<Homework> homeworks) async {
    final next = Set<String>.from(_completedHomeworkIds);
    var changed = false;
    for (final hw in homeworks) {
      final key = homeworkCompletionKey(hw).trim();
      if (key.isNotEmpty && next.add(key)) {
        changed = true;
      }
    }
    if (!changed) return;
    _completedHomeworkIds = next;
    _completedHomeworkVersion++;
    notifyListeners();

    final capturedHwKey = _scopedHomeworkKey;
    final capturedAcctKey = _activeAccountKey;
    final queued = _saveQueue.then((_) async {
      await saveCompletedHomeworkIdsToPrefs(next, prefsKey: capturedHwKey);
      await HomeworkReminderService.instance.resyncWithCachedData(
        completedHomeworkIds: next,
        prefsOverride: _prefs,
        accountKeyOverride: capturedAcctKey,
      );
      await HomeWidgetSyncService.instance.resyncHomeworksWithCompletedIds(
        next,
        prefsOverride: _prefs,
      );
    }).catchError((_) {});
    _saveQueue = queued;
    return queued;
  }

  /// Synchronously updates in-memory state, notifies all listeners immediately,
  /// writes to `SharedPreferences` right away, and serializes full persistence.
  Future<void> updatePrefs(UserProfilePrefs nextPrefs) {
    final synced = nextPrefs.syncActiveAccountProfileBucket(
      _activeAccountKey,
      previous: _prefs,
    );
    final normalized = synced.effectiveForPlatform();
    _prefs = normalized;
    _prefsVersion++;
    UserProfilePrefs.syncActiveGlobals(normalized);
    notifyListeners();

    final queued = _saveQueue.then((_) async {
      await _storage.saveProfilePrefs(normalized);
    }).catchError((_) {});
    _saveQueue = queued;
    return queued;
  }

  /// Convenience transform helper over current [prefs].
  Future<void> updateWith(
    UserProfilePrefs Function(UserProfilePrefs current) transform,
  ) {
    return updatePrefs(transform(_prefs));
  }

  /// Toggles isolated showcase Demo Mode (`Kovács Bence` dataset) without
  /// touching stored real credentials or KRÉTA caches.
  Future<void> setDemoModeEnabled(bool enabled) =>
      updateWith((p) => p.withDemoMode(enabled));

  /// Toggles playful Hungarian greetings on the Home screen.
  Future<void> setFunGreetingsEnabled(bool enabled) =>
      updateWith((p) => p.withFunGreetings(enabled));

  /// Waits for any in-flight persistence writes to finish (useful in tests).
  Future<void> flushPersistence() => _saveQueue;
}

/// Reactive theme controller derived from [SettingsProvider].
class ThemeProvider extends ChangeNotifier {
  final SettingsProvider _settings;
  _ThemeSnapshot _snapshot;

  ThemeProvider(this._settings)
      : _snapshot = _ThemeSnapshot.fromPrefs(_settings.prefs) {
    _settings.addListener(_handleSettingsChanged);
  }

  UserProfilePrefs get prefs => _settings.prefs;

  AdaptiveContrastTokens get contrastTokens =>
      AdaptiveContrastTokens.resolve(_settings.prefs);
  Color get adaptivePrimaryText => contrastTokens.primaryText;
  Color get adaptiveSecondaryText => contrastTokens.secondaryText;
  Color get adaptiveIconColor => contrastTokens.iconColor;
  Color get adaptiveCardFill => contrastTokens.cardFill;
  Color get adaptiveCardBorder => contrastTokens.cardBorder;

  bool get isLight {
    final preset = BackgroundPresetInfo.resolve(_settings.prefs);
    if (_snapshot.hasAnimatedBackdrop ||
        _snapshot.hasCustomBackdrop ||
        preset.id != 'pure_oled') {
      return contrastTokens.isLightBackdrop;
    }
    return _snapshot.themeStyle == AppThemeStyle.light;
  }

  bool get isDark => !isLight;
  bool get isPureOled =>
      !_snapshot.hasAnimatedBackdrop &&
      !_snapshot.hasCustomBackdrop &&
      _snapshot.themeStyle == AppThemeStyle.oledPureBlack &&
      _snapshot.backgroundPreset == 'pure_oled';
  bool get liquidGlassEnabled => _snapshot.liquidGlassEnabled;
  bool get hasSoftBlur => liquidGlassEnabled;
  LiquidGlassMode get liquidGlassMode => _snapshot.liquidGlassMode;
  AnimatedBackdropPreset get animatedBackdropPreset =>
      _snapshot.animatedBackdropPreset;
  double get cardOpacity => _snapshot.cardOpacity;
  double get cardBlurSigma => _snapshot.cardBlurSigma;
  String get backgroundPreset => _snapshot.backgroundPreset;

  ThemeData buildLightTheme([ColorScheme? dynamicLight]) {
    return OledTheme.buildTheme(
      prefs: _settings.prefs.copyWith(themeStyle: AppThemeStyle.light),
      dynamicScheme: dynamicLight,
    );
  }

  ThemeData buildDarkTheme([ColorScheme? dynamicDark]) {
    final style = _settings.prefs.themeStyle == AppThemeStyle.light
        ? AppThemeStyle.oledPureBlack
        : _settings.prefs.themeStyle;
    return OledTheme.buildTheme(
      prefs: _settings.prefs.copyWith(themeStyle: style),
      dynamicScheme: dynamicDark,
    );
  }

  void _handleSettingsChanged() {
    final next = _ThemeSnapshot.fromPrefs(_settings.prefs);
    if (next != _snapshot) {
      _snapshot = next;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _settings.removeListener(_handleSettingsChanged);
    super.dispose();
  }
}

class _ThemeSnapshot {
  final AppThemeStyle themeStyle;
  final bool useDynamicColor;
  final int seedColorValue;
  final bool uwuModeEnabled;
  final bool christmasModeEnabled;
  final String appIconPreset;
  final String backgroundPreset;
  final bool liquidGlassEnabled;
  final LiquidGlassMode liquidGlassMode;
  final bool hasCustomBackdrop;
  final String? customBackdropPath;
  final double customBackdropDim;
  final double customBackdropLuminance;
  final AnimatedBackdropPreset animatedBackdropPreset;
  final double cardOpacity;

  bool get hasAnimatedBackdrop =>
      animatedBackdropPreset != AnimatedBackdropPreset.off;
  final double cardBlurSigma;
  final Map<int, int> customGradeColors;
  final ModalCloseButtonMode modalCloseMode;
  final bool minimalistModeEnabled;
  final bool customSkinEnabled;
  final String customSkinCss;

  const _ThemeSnapshot({
    required this.themeStyle,
    required this.useDynamicColor,
    required this.seedColorValue,
    required this.uwuModeEnabled,
    required this.christmasModeEnabled,
    required this.appIconPreset,
    required this.backgroundPreset,
    required this.liquidGlassEnabled,
    required this.liquidGlassMode,
    required this.hasCustomBackdrop,
    required this.customBackdropPath,
    required this.customBackdropDim,
    required this.customBackdropLuminance,
    required this.animatedBackdropPreset,
    required this.cardOpacity,
    required this.cardBlurSigma,
    required this.customGradeColors,
    required this.modalCloseMode,
    required this.minimalistModeEnabled,
    required this.customSkinEnabled,
    required this.customSkinCss,
  });

  factory _ThemeSnapshot.fromPrefs(UserProfilePrefs p) => _ThemeSnapshot(
        themeStyle: p.themeStyle,
        useDynamicColor: p.useDynamicColor,
        seedColorValue: p.seedColorValue,
        uwuModeEnabled: p.uwuModeEnabled,
        christmasModeEnabled: p.christmasModeEnabled,
        appIconPreset: p.appIconPreset,
        backgroundPreset: p.backgroundPreset,
        liquidGlassEnabled: p.liquidGlassEnabled,
        liquidGlassMode: p.liquidGlassMode,
        hasCustomBackdrop: p.hasCustomBackdrop,
        customBackdropPath: p.customBackdropPath,
        customBackdropDim: p.customBackdropDim,
        customBackdropLuminance: p.customBackdropLuminance,
        animatedBackdropPreset: p.animatedBackdropPreset,
        cardOpacity: p.cardOpacity,
        cardBlurSigma: p.cardBlurSigma,
        customGradeColors: p.customGradeColors,
        modalCloseMode: p.modalCloseMode,
        minimalistModeEnabled: p.minimalistModeEnabled,
        customSkinEnabled: p.customSkinEnabled,
        customSkinCss: p.customSkinCss,
      );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is _ThemeSnapshot &&
        other.themeStyle == themeStyle &&
        other.useDynamicColor == useDynamicColor &&
        other.seedColorValue == seedColorValue &&
        other.uwuModeEnabled == uwuModeEnabled &&
        other.christmasModeEnabled == christmasModeEnabled &&
        other.appIconPreset == appIconPreset &&
        other.backgroundPreset == backgroundPreset &&
        other.liquidGlassEnabled == liquidGlassEnabled &&
        other.liquidGlassMode == liquidGlassMode &&
        other.hasCustomBackdrop == hasCustomBackdrop &&
        other.customBackdropPath == customBackdropPath &&
        other.customBackdropDim == customBackdropDim &&
        other.customBackdropLuminance == customBackdropLuminance &&
        other.animatedBackdropPreset == animatedBackdropPreset &&
        other.cardOpacity == cardOpacity &&
        other.cardBlurSigma == cardBlurSigma &&
        other.modalCloseMode == modalCloseMode &&
        other.minimalistModeEnabled == minimalistModeEnabled &&
        other.customSkinEnabled == customSkinEnabled &&
        other.customSkinCss == customSkinCss &&
        mapEquals(other.customGradeColors, customGradeColors);
  }

  @override
  int get hashCode => Object.hashAll([
        themeStyle,
        useDynamicColor,
        seedColorValue,
        uwuModeEnabled,
        christmasModeEnabled,
        appIconPreset,
        backgroundPreset,
        liquidGlassEnabled,
        liquidGlassMode,
        hasCustomBackdrop,
        customBackdropPath,
        customBackdropDim,
        customBackdropLuminance,
        animatedBackdropPreset,
        cardOpacity,
        cardBlurSigma,
        modalCloseMode,
        minimalistModeEnabled,
        customSkinEnabled,
        customSkinCss,
        customGradeColors.length,
      ]);
}

/// Reactive commute controller managing MenetrendGO evaluation state.
///
/// Immediately recalculates walking durations & evaluations locally when
/// `walkingSpeedKmh` ("séta tempó") or buffer/favorites change, and suppresses
/// live delay notification spam on settings-driven updates or refreshes.
class CommuteProvider extends ChangeNotifier {
  final SettingsProvider _settings;
  final MenetrendService _menetrendService;

  CommuteEvaluation? _evaluation;
  bool _isLoading = false;
  List<Lesson> _todaysLessons = const <Lesson>[];
  bool _hasLessons = false;
  _CommuteSettingsSnapshot _lastSnapshot;
  int _syncEpoch = 0;

  CommuteProvider(
    this._settings, {
    MenetrendService? menetrendService,
  })  : _menetrendService = menetrendService ?? MenetrendService(),
        _lastSnapshot = _CommuteSettingsSnapshot.fromPrefs(_settings.prefs) {
    _settings.addListener(_handleSettingsChanged);
  }

  CommuteEvaluation? get evaluation => _evaluation;
  bool get isLoading => _isLoading;
  List<Lesson> get todaysLessons => _todaysLessons;
  bool get hasLessons => _hasLessons;

  static bool _hasEvaluationChanged(
    CommuteEvaluation? prev,
    CommuteEvaluation? next,
  ) {
    if (prev == null || next == null) return prev != next;
    return !prev.isMeaningfullyEqual(next) ||
        prev.minutesUntilDeparture != next.minutesUntilDeparture ||
        prev.minutesUntilWalkStart != next.minutesUntilWalkStart;
  }

  void setLessons(List<Lesson> lessons, {DateTime? nowOverride}) {
    _todaysLessons = lessons;
    _hasLessons = true;
    if (_evaluation != null) {
      revalidateForNow(
        nowOverride ?? _evaluation!.now,
        todaysLessons: lessons,
      );
    }
  }

  /// Directly seeds an evaluation (useful in tests or SSR hydration) and notifies listeners.
  void setEvaluationForTesting(CommuteEvaluation? evaluation) {
    _evaluation = evaluation;
    notifyListeners();
  }

  /// Synchronously re-evaluates in-memory commute visibility and trip
  /// eligibility at [now] without requiring a manual pull-to-refresh.
  void revalidateForNow(
    DateTime now, {
    List<Lesson>? todaysLessons,
  }) {
    if (todaysLessons != null) {
      _todaysLessons = todaysLessons;
      _hasLessons = true;
    }
    final current = _evaluation;
    if (current == null) return;

    final next = MenetrendService.filterVisibleEvaluation(
      evaluation: current,
      todaysLessons: _hasLessons ? _todaysLessons : null,
      prefs: _settings.prefs,
      now: now,
    );

    if (next == null) {
      _evaluation = null;
      _isLoading = false;
      notifyListeners();
      unawaited(MenetrendService.cancelAlarms());
      return;
    }

    if (_hasEvaluationChanged(current, next)) {
      _evaluation = next;
      notifyListeners();
    }
  }

  Future<void> syncLive({
    List<Lesson>? todaysLessons,
    bool allowDelayNotifications = true,
    DateTime? nowOverride,
  }) async {
    if (todaysLessons != null) {
      _todaysLessons = todaysLessons;
      _hasLessons = true;
    }
    final prefs = _settings.prefs;
    if (!prefs.transitCardEnabled || !prefs.transitConfigured) {
      ++_syncEpoch;
      if (_evaluation != null || _isLoading) {
        _evaluation = null;
        _isLoading = false;
        notifyListeners();
      }
      unawaited(MenetrendService.cancelAlarms());
      return;
    }

    final effectiveNow = (nowOverride ?? DateTime.now()).toLocal();
    final window = MenetrendService.commuteWindowForLessons(
      now: effectiveNow,
      lessons: _todaysLessons,
    );
    if (window == null) {
      ++_syncEpoch;
      if (_evaluation != null || _isLoading) {
        _evaluation = null;
        _isLoading = false;
        notifyListeners();
      }
      unawaited(MenetrendService.cancelAlarms());
      return;
    }

    final epoch = ++_syncEpoch;
    if (_evaluation != null && _evaluation!.isMorningMode != window) {
      _evaluation = null;
    }
    final hadEval = _evaluation != null;
    if (!hadEval && !_isLoading) {
      _isLoading = true;
      if (!_disposed) notifyListeners();
    }

    CommuteEvaluation? eval;
    try {
      eval = await _menetrendService.fetchLiveCommuteEvaluation(
        todaysLessons: _todaysLessons,
        prefs: prefs,
        nowOverride: nowOverride,
      );
    } catch (_) {
      eval = null;
    }
    if (_disposed || epoch != _syncEpoch) return;

    final prevEval = _evaluation;
    final evalChanged = _hasEvaluationChanged(prevEval, eval);
    final loadingChanged = _isLoading;
    _evaluation = eval;
    _isLoading = false;
    if (evalChanged || loadingChanged) {
      notifyListeners();
    }

    if (eval != null) {
      unawaited(
        MenetrendService.syncNotificationsForEvaluation(
          evaluation: eval,
          prefs: prefs,
          allowDelayNotification: allowDelayNotifications,
        ).then<void>((_) {}, onError: (_, _) {}),
      );
    }
  }

  void _handleSettingsChanged() {
    final nextPrefs = _settings.prefs;
    final next = _CommuteSettingsSnapshot.fromPrefs(nextPrefs);
    if (next == _lastSnapshot) return;
    final prev = _lastSnapshot;
    _lastSnapshot = next;

    if (!nextPrefs.transitCardEnabled || !nextPrefs.transitConfigured) {
      ++_syncEpoch;
      if (_evaluation != null || _isLoading) {
        _evaluation = null;
        _isLoading = false;
        notifyListeners();
      }
      MenetrendService.cancelAlarms();
      return;
    }

    final needsLiveFetch = _evaluation == null ||
        prev.requiresNetworkRefresh(next);

    if (_evaluation != null) {
      final recalculated = _evaluation!.recalculateForPrefs(nextPrefs);
      final filtered = MenetrendService.filterVisibleEvaluation(
        evaluation: recalculated,
        todaysLessons: _hasLessons ? _todaysLessons : null,
        prefs: nextPrefs,
        now: recalculated.now,
      );
      _evaluation = filtered;
      notifyListeners();
      if (filtered != null) {
        // Update morning departure alarm without firing delay notification spam.
        MenetrendService.syncNotificationsForEvaluation(
          evaluation: filtered,
          prefs: nextPrefs,
          allowDelayNotification: false,
        );
      } else {
        MenetrendService.cancelAlarms();
      }
    }

    if (needsLiveFetch) {
      unawaited(syncLive(allowDelayNotifications: false));
    }
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    ++_syncEpoch;
    _settings.removeListener(_handleSettingsChanged);
    super.dispose();
  }
}

class _CommuteSettingsSnapshot {
  final bool transitCardEnabled;
  final String transitHomeStation;
  final String transitSchoolStation;
  final String homeAddress;
  final String schoolAddress;
  final bool transitAllowTrain;
  final bool transitAllowCoach;
  final bool transitAllowLocalBus;
  final bool transitAllowTramSubway;
  final double walkingSpeedKmh;
  final int walkingDurationMinutes;
  final int walkHomeToBusMinutes;
  final int walkHomeToTrainMinutes;
  final int walkSchoolToBusMinutes;
  final int walkSchoolToTrainMinutes;
  final int transitAlertBufferMinutes;
  final bool transitNotificationsEnabled;
  final String favoriteRoute1stPeriod;
  final String favoriteRoute2ndPeriod;
  final String commuteDaysJson;

  const _CommuteSettingsSnapshot({
    required this.transitCardEnabled,
    required this.transitHomeStation,
    required this.transitSchoolStation,
    required this.homeAddress,
    required this.schoolAddress,
    required this.transitAllowTrain,
    required this.transitAllowCoach,
    required this.transitAllowLocalBus,
    required this.transitAllowTramSubway,
    required this.walkingSpeedKmh,
    required this.walkingDurationMinutes,
    required this.walkHomeToBusMinutes,
    required this.walkHomeToTrainMinutes,
    required this.walkSchoolToBusMinutes,
    required this.walkSchoolToTrainMinutes,
    required this.transitAlertBufferMinutes,
    required this.transitNotificationsEnabled,
    required this.favoriteRoute1stPeriod,
    required this.favoriteRoute2ndPeriod,
    required this.commuteDaysJson,
  });

  factory _CommuteSettingsSnapshot.fromPrefs(UserProfilePrefs p) =>
      _CommuteSettingsSnapshot(
        transitCardEnabled: p.transitCardEnabled,
        transitHomeStation: p.transitHomeStation,
        transitSchoolStation: p.transitSchoolStation,
        homeAddress: '${p.homeAddress}|${p.homeAddressLat}|${p.homeAddressLon}',
        schoolAddress:
            '${p.schoolAddress}|${p.schoolAddressLat}|${p.schoolAddressLon}',
        transitAllowTrain: p.transitAllowTrain,
        transitAllowCoach: p.transitAllowCoach,
        transitAllowLocalBus: p.transitAllowLocalBus,
        transitAllowTramSubway: p.transitAllowTramSubway,
        walkingSpeedKmh: p.walkingSpeedKmh,
        walkingDurationMinutes: p.walkingDurationMinutes,
        walkHomeToBusMinutes: p.walkHomeToBusMinutes,
        walkHomeToTrainMinutes: p.walkHomeToTrainMinutes,
        walkSchoolToBusMinutes: p.walkSchoolToBusMinutes,
        walkSchoolToTrainMinutes: p.walkSchoolToTrainMinutes,
        transitAlertBufferMinutes: p.transitAlertBufferMinutes,
        transitNotificationsEnabled: p.transitNotificationsEnabled,
        favoriteRoute1stPeriod: p.favoriteRoute1stPeriod,
        favoriteRoute2ndPeriod: p.favoriteRoute2ndPeriod,
        commuteDaysJson: _safeEncodeCommuteDays(p.extras['commuteDays']),
      );

  static String _safeEncodeCommuteDays(Object? raw) {
    try {
      return jsonEncode(raw);
    } catch (_) {
      return raw?.toString() ?? 'null';
    }
  }

  bool requiresNetworkRefresh(_CommuteSettingsSnapshot other) =>
      transitHomeStation != other.transitHomeStation ||
      transitSchoolStation != other.transitSchoolStation ||
      homeAddress != other.homeAddress ||
      schoolAddress != other.schoolAddress ||
      transitAllowTrain != other.transitAllowTrain ||
      transitAllowCoach != other.transitAllowCoach ||
      transitAllowLocalBus != other.transitAllowLocalBus ||
      transitAllowTramSubway != other.transitAllowTramSubway ||
      commuteDaysJson != other.commuteDaysJson;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is _CommuteSettingsSnapshot &&
        other.transitCardEnabled == transitCardEnabled &&
        other.transitHomeStation == transitHomeStation &&
        other.transitSchoolStation == transitSchoolStation &&
        other.homeAddress == homeAddress &&
        other.schoolAddress == schoolAddress &&
        other.transitAllowTrain == transitAllowTrain &&
        other.transitAllowCoach == transitAllowCoach &&
        other.transitAllowLocalBus == transitAllowLocalBus &&
        other.transitAllowTramSubway == transitAllowTramSubway &&
        other.walkingSpeedKmh == walkingSpeedKmh &&
        other.walkingDurationMinutes == walkingDurationMinutes &&
        other.walkHomeToBusMinutes == walkHomeToBusMinutes &&
        other.walkHomeToTrainMinutes == walkHomeToTrainMinutes &&
        other.walkSchoolToBusMinutes == walkSchoolToBusMinutes &&
        other.walkSchoolToTrainMinutes == walkSchoolToTrainMinutes &&
        other.transitAlertBufferMinutes == transitAlertBufferMinutes &&
        other.transitNotificationsEnabled == transitNotificationsEnabled &&
        other.favoriteRoute1stPeriod == favoriteRoute1stPeriod &&
        other.favoriteRoute2ndPeriod == favoriteRoute2ndPeriod &&
        other.commuteDaysJson == commuteDaysJson;
  }

  @override
  int get hashCode => Object.hash(
        transitCardEnabled,
        transitHomeStation,
        transitSchoolStation,
        homeAddress,
        schoolAddress,
        transitAllowTrain,
        transitAllowCoach,
        transitAllowLocalBus,
        transitAllowTramSubway,
        walkingSpeedKmh,
        walkingDurationMinutes,
        walkHomeToBusMinutes,
        walkHomeToTrainMinutes,
        walkSchoolToBusMinutes,
        walkSchoolToTrainMinutes,
        transitAlertBufferMinutes,
        transitNotificationsEnabled,
        favoriteRoute1stPeriod,
        favoriteRoute2ndPeriod,
        commuteDaysJson,
      );
}

/// Inherited scope exposing [SettingsProvider], [ThemeProvider], and [CommuteProvider]
/// cleanly down the widget tree (including modal routes and pushed settings screens).
class AppProvidersScope extends InheritedWidget {
  final SettingsProvider settings;
  final ThemeProvider theme;
  final CommuteProvider commute;

  const AppProvidersScope({
    super.key,
    required this.settings,
    required this.theme,
    required this.commute,
    required super.child,
  });

  static AppProvidersScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<AppProvidersScope>();
  }

  @override
  bool updateShouldNotify(covariant AppProvidersScope oldWidget) =>
      settings != oldWidget.settings ||
      theme != oldWidget.theme ||
      commute != oldWidget.commute;
}

/// Fine-grained selector widget for [Listenable] providers (analogous to
/// `.select(...)`), rebuilding ONLY when [selector] produces a value distinct
/// from the previous snapshot.
class ProviderSelector<T extends Listenable, S> extends StatefulWidget {
  final T listenable;
  final S Function(T provider) selector;
  final Widget Function(BuildContext context, S value, Widget? child) builder;
  final Widget? child;

  const ProviderSelector({
    super.key,
    required this.listenable,
    required this.selector,
    required this.builder,
    this.child,
  });

  @override
  State<ProviderSelector<T, S>> createState() => _ProviderSelectorState<T, S>();
}

class _ProviderSelectorState<T extends Listenable, S>
    extends State<ProviderSelector<T, S>> {
  late S _selected;

  @override
  void initState() {
    super.initState();
    _selected = widget.selector(widget.listenable);
    widget.listenable.addListener(_handleChanged);
  }

  @override
  void didUpdateWidget(covariant ProviderSelector<T, S> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.listenable != widget.listenable) {
      oldWidget.listenable.removeListener(_handleChanged);
      widget.listenable.addListener(_handleChanged);
    }
    _selected = widget.selector(widget.listenable);
  }

  void _handleChanged() {
    if (!mounted) return;
    final next = widget.selector(widget.listenable);
    if (next != _selected) {
      setState(() => _selected = next);
    }
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_handleChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(context, _selected, widget.child);
  }
}
