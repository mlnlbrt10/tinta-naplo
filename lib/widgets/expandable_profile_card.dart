import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lgw;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../providers/app_providers.dart';
import '../screens/school_year_schedule_screen.dart';
import '../services/demo_data_service.dart';
import '../services/github_updater_service.dart';
import '../services/kreta_client.dart';
import '../services/school_year_schedule_service.dart';
import '../services/tinta_wrapped_service.dart';
import '../services/token_storage_service.dart';
import '../services/wear_sync_service.dart';
import '../screens/tinta_wrapped_screen.dart';
import '../theme/oled_theme.dart';
import '../utils/greeting_utils.dart';
import '../utils/platform_support.dart';
import '../utils/uwu_helper.dart';
import 'animation_helpers.dart';
import 'bug_report_sheet.dart';
import 'frosted_inspection_modal.dart';
import 'glass_card.dart';
import 'real_liquid_glass.dart';
import 'tinta_liquid_glass.dart';
import 'tinta_toast.dart';

/// In-memory cache avoiding repeated synchronous `File.existsSync()` disk
/// calls during 120Hz `build()` / app-exit lifecycle transitions.
final Map<String, bool> _avatarFileExistsCache = <String, bool>{};

File? _resolveCachedExistingPhotoFile(String? rawPath) {
  final path = rawPath?.trim();
  if (path == null || path.isEmpty) return null;
  final cached = _avatarFileExistsCache[path];
  if (cached != null) {
    return cached ? File(path) : null;
  }
  final file = File(path);
  final exists = file.existsSync();
  if (_avatarFileExistsCache.length > 24) {
    _avatarFileExistsCache.clear();
  }
  _avatarFileExistsCache[path] = exists;
  return exists ? file : null;
}

/// Sleek top-right CircleAvatar icon for the HomeScreen AppBar.
/// Wrapped in a `Hero('profile_avatar_hero')` so tapping animates the avatar
/// smoothly into the expanded Profile sheet and boomerangs it back on dismiss.
class ProfileTopBarAvatar extends StatelessWidget {
  final UserProfilePrefs prefs;
  final String? accountKey;
  final VoidCallback onTap;
  final String heroTag;

  const ProfileTopBarAvatar({
    super.key,
    required this.prefs,
    this.accountKey,
    required this.onTap,
    this.heroTag = 'home_profile_avatar_hero',
  });

  File? _resolveValidPhotoFile(BuildContext context) {
    if (prefs.demoModeEnabled) return null;
    final resolvedKey = accountKey ??
        AppProvidersScope.maybeOf(context)?.settings.activeAccountKey;
    final path = resolvedKey != null && resolvedKey.isNotEmpty
        ? prefs.photoPathForAccount(resolvedKey)
        : prefs.customPhotoPath;
    return _resolveCachedExistingPhotoFile(path);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final avatarAccent = prefs.christmasModeEnabled
        ? OledTheme.christmasRedDark
        : scheme.primary;
    final photoFile = _resolveValidPhotoFile(context);
    final isDemo = prefs.demoModeEnabled;
    final isMinimalist = prefs.minimalistModeEnabled;
    final avatarRadius = isMinimalist ? 14.0 : 19.0;

    final avatarDiameter = (avatarRadius + (isMinimalist ? 1.5 : 2.0)) * 2;
    final isRealGlass = TintaLiquidGlassManager.isRealGlassActive(prefs);

    final Widget avatarCore = SizedBox.square(
      dimension: avatarDiameter,
      child: FittedBox(
        fit: BoxFit.contain,
        child: Container(
          padding: EdgeInsets.all(isMinimalist ? 1.5 : 2),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: avatarAccent.withValues(alpha: 0.9),
              width: isMinimalist ? 1.5 : 2,
            ),
          ),
          child: isDemo
              ? DemoStudentAvatar(
                  size: avatarRadius * 2,
                  accentColor: avatarAccent,
                )
              : CircleAvatar(
                  radius: avatarRadius,
                  backgroundColor: avatarAccent.withValues(alpha: 0.2),
                  backgroundImage:
                      photoFile != null ? FileImage(photoFile) : null,
                  child: photoFile == null
                      ? Icon(
                          Icons.person_rounded,
                          color: avatarAccent,
                          size: isMinimalist ? 16 : 20,
                        )
                      : null,
                ),
        ),
      ),
    );

    final Widget heroWrappedAvatar = BoomerangBadgeHero(
      tag: heroTag,
      child: avatarCore,
    );

    if (isIOSPlatform) {
      return Padding(
        padding: EdgeInsets.only(right: isMinimalist ? 10 : 14),
        child: IosLiquidRubberBounce(
          onTap: onTap,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              SizedBox.square(
                dimension: avatarDiameter,
                child: Center(child: heroWrappedAvatar),
              ),
              if (prefs.christmasModeEnabled)
                Positioned(
                  top: -3,
                  right: -3,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: OledTheme.christmasGreenPine,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 1.4),
                      ),
                      child: const Icon(
                        Icons.ac_unit_rounded,
                        size: 9,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    if (isRealGlass) {
      return Padding(
        padding: EdgeInsets.only(right: isMinimalist ? 10 : 14),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            lgw.GlassButton.custom(
              onTap: onTap,
              width: avatarDiameter,
              height: avatarDiameter,
              useOwnLayer: true,
              quality: RealLiquidGlassTheme.resolveQuality(),
              stretch: RealLiquidGlassTheme.buttonStretch,
              interactionScale: RealLiquidGlassTheme.buttonInteractionScale,
              shape: const lgw.LiquidOval(),
              settings: RealLiquidGlassTheme.trackSettings(
                brightness: Theme.of(context).brightness,
              ),
              child: Center(child: heroWrappedAvatar),
            ),
            if (prefs.christmasModeEnabled)
              Positioned(
                top: -3,
                right: -3,
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: OledTheme.christmasGreenPine,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 1.4),
                    ),
                    child: const Icon(
                      Icons.ac_unit_rounded,
                      size: 9,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.only(right: isMinimalist ? 10 : 14),
      child: TactileBounce(
        onTap: onTap,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            heroWrappedAvatar,
            if (prefs.christmasModeEnabled)
              Positioned(
                top: -3,
                right: -3,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: OledTheme.christmasGreenPine,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.4),
                  ),
                  child: const Icon(
                    Icons.ac_unit_rounded,
                    size: 9,
                    color: Colors.white,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Opens the streamlined Profile & Settings modal bottom sheet using
/// [showFloatingGlassSheet] so the card floats detached with Liquid Glass
/// translucency while `Hero('profile_avatar_hero')` boomerangs linearly
/// between the top-right AppBar and the expanded profile sheet.
Future<void> showStreamlinedProfileSheet({
  required BuildContext context,
  required Student? student,
  required StoredSession session,
  KretaClient? kretaClient,
  WearSyncService? wearSyncService,
  DashboardData? dashboardData,
  required UserProfilePrefs prefs,
  required ValueChanged<UserProfilePrefs> onPrefsChanged,
  required VoidCallback onOpenFullSettings,
  VoidCallback? onOpenMessages,
  ValueChanged<TintaWrappedPeriod>? onOpenWrapped,
  DateTime Function()? clock,
  int unreadMessagesCount = 0,
  Rect? sourceRect,
  String heroTag = 'home_profile_avatar_hero',
}) {
  HapticFeedback.lightImpact();

  return showFloatingGlassSheet<void>(
    context: context,
    prefs: prefs,
    sourceRect: sourceRect ?? captureSourceRect(context),
    barrierColor: resolveSoftBlurBarrierColor(
      context,
      prefs: prefs,
      solidDarkAlpha: 0.65,
      solidLightAlpha: 0.45,
      glassDarkAlpha: 0.46,
      glassLightAlpha: 0.30,
    ),
    builder: (sheetContext) {
      return _StreamlinedProfileModalSheet(
        student: student,
        session: session,
        kretaClient: kretaClient,
        wearSyncService: wearSyncService,
        dashboardData: dashboardData,
        initialPrefs: prefs,
        onPrefsChanged: onPrefsChanged,
        onOpenFullSettings: () {
          FocusManager.instance.primaryFocus?.unfocus();
          Navigator.of(sheetContext).pop();
          onOpenFullSettings();
        },
        onOpenMessages: onOpenMessages == null
            ? null
            : () {
                FocusManager.instance.primaryFocus?.unfocus();
                Navigator.of(sheetContext).pop();
                onOpenMessages();
              },
        onOpenWrapped: onOpenWrapped == null
            ? null
            : (period) {
                FocusManager.instance.primaryFocus?.unfocus();
                Navigator.of(sheetContext).pop();
                onOpenWrapped(period);
              },
        clock: clock,
        unreadMessagesCount: unreadMessagesCount,
        heroTag: heroTag,
      );
    },
  );
}

class _StreamlinedProfileModalSheet extends StatefulWidget {
  final Student? student;
  final StoredSession session;
  final KretaClient? kretaClient;
  final WearSyncService? wearSyncService;
  final DashboardData? dashboardData;
  final UserProfilePrefs initialPrefs;
  final ValueChanged<UserProfilePrefs> onPrefsChanged;
  final VoidCallback onOpenFullSettings;
  final VoidCallback? onOpenMessages;
  final ValueChanged<TintaWrappedPeriod>? onOpenWrapped;
  final DateTime Function()? clock;
  final int unreadMessagesCount;
  final String heroTag;

  const _StreamlinedProfileModalSheet({
    required this.student,
    required this.session,
    this.kretaClient,
    this.wearSyncService,
    this.dashboardData,
    required this.initialPrefs,
    required this.onPrefsChanged,
    required this.onOpenFullSettings,
    this.onOpenMessages,
    this.onOpenWrapped,
    this.clock,
    this.unreadMessagesCount = 0,
    this.heroTag = 'home_profile_avatar_hero',
  });

  @override
  State<_StreamlinedProfileModalSheet> createState() =>
      _StreamlinedProfileModalSheetState();
}

class _StreamlinedProfileModalSheetState
    extends State<_StreamlinedProfileModalSheet>
    with SingleTickerProviderStateMixin {
  late UserProfilePrefs _prefs;
  final ImagePicker _imagePicker = ImagePicker();
  SchoolYearSchedule? _schoolYearSchedule;
  String? _pinnedCountdownEventId;
  String _appVersion = '4.1';
  late final AnimationController _boomerangSwapCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 340),
  );
  bool _isSwappingAccount = false;

  @override
  void initState() {
    super.initState();
    _prefs = widget.initialPrefs;
    SchoolYearScheduleService.instance.pinnedCountdownRevision
        .addListener(_onPinnedCountdownChanged);
    unawaited(_loadSchoolYearPreview());
    unawaited(_loadAppVersion());
  }

  void _onPinnedCountdownChanged() {
    if (mounted) {
      unawaited(_loadSchoolYearPreview());
    }
  }

  Future<void> _loadAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final raw = info.version.trim();
      if (raw.isNotEmpty && mounted) {
        setState(() {
          _appVersion = GitHubUpdaterService.formatDisplayVersion(raw);
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    SchoolYearScheduleService.instance.pinnedCountdownRevision
        .removeListener(_onPinnedCountdownChanged);
    _boomerangSwapCtrl.dispose();
    super.dispose();
  }

  Future<void> _performBoomerangAccountSwitch(
    SettingsProvider? settings,
    String targetAccountKey,
  ) async {
    if (_isSwappingAccount) return;
    _isSwappingAccount = true;
    HapticFeedback.selectionClick();
    try {
      await _boomerangSwapCtrl.forward(from: 0.0);
    } catch (_) {}
    if (!mounted) return;
    Navigator.of(context).pop();
    await settings?.onSwitchAccount?.call(targetAccountKey);
  }

  String get _effectiveInstituteCode =>
      SchoolYearScheduleService.resolveEffectiveInstituteCode(
        instituteCode: widget.session.instituteCode,
        student: widget.student,
      ) ??
      widget.session.instituteCode;

  Future<void> _loadSchoolYearPreview() async {
    final instCode = _effectiveInstituteCode;
    final schedule =
        await SchoolYearScheduleService.instance.loadCachedOrFallback(
      student: widget.student,
      instituteCode: instCode,
    );
    final pinnedId = await SchoolYearScheduleService.instance
        .loadPinnedCountdownEventId(instCode);
    if (!mounted) return;
    setState(() {
      _schoolYearSchedule = schedule;
      _pinnedCountdownEventId = pinnedId;
    });
  }

  void _applyPrefs(UserProfilePrefs next) {
    UserProfilePrefs.syncActiveGlobals(next);
    final scope = AppProvidersScope.maybeOf(context);
    if (scope != null) {
      scope.settings.updatePrefs(next);
    } else {
      TokenStorageService.saveProfilePrefsToSharedPrefs(next);
      widget.onPrefsChanged(next);
    }
    setState(() => _prefs = next);
  }

  Future<void> _openNicknameEditorPopup(UserProfilePrefs activePrefs) async {
    HapticFeedback.selectionClick();
    final ctrl = TextEditingController(text: activePrefs.nickname ?? '');
    await showFloatingGlassSheet<void>(
      context: context,
      prefs: activePrefs,
      builder: (sheetCtx) {
        return SheetDisposableScope(
          disposables: [ctrl],
          builder: (_) => StatefulBuilder(
            builder: (innerCtx, setSheetState) {
              final theme = Theme.of(innerCtx);
              final scheme = theme.colorScheme;
              final closeMode = activePrefs.modalCloseMode;
              final hasSavedNickname =
                  (activePrefs.nickname ?? '').trim().isNotEmpty;
              final fullName = (widget.student?.name ?? '').trim();

              void commitNickname([String? explicitValue]) {
                final trimmed = (explicitValue ?? ctrl.text).trim();
                final currentKey =
                    TokenStorageService.accountKeyForSession(widget.session);
                _applyPrefs(
                  activePrefs.withAccountNickname(
                    currentKey,
                    trimmed.isEmpty ? null : trimmed,
                  ),
                );
                FocusManager.instance.primaryFocus?.unfocus();
                Navigator.of(sheetCtx).pop();
              }

              return ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: FrostedBottomSheetSurface(
                  key: const ValueKey<String>('profile-nickname-sheet'),
                  prefs: activePrefs,
                  showDragHandle: true,
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    physics: const FloatingSheetScrollPhysics(
                      parent: AlwaysScrollableScrollPhysics(),
                    ),
                    child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: scheme.primary.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(
                                  Icons.badge_outlined,
                                  size: 20,
                                  color: scheme.primary,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      uwuLabel(
                                        'Becenév',
                                        enabled: activePrefs.uwuModeEnabled,
                                      ),
                                      style:
                                          theme.textTheme.titleMedium?.copyWith(
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                    if (fullName.isNotEmpty)
                                      Text(
                                        fullName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style:
                                            theme.textTheme.bodySmall?.copyWith(
                                          color: scheme.onSurface
                                              .withValues(alpha: 0.62),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              if (closeMode.showTopX) ...[
                                const SizedBox(width: 8),
                                PopupTopCloseButton(
                                  onTap: () => Navigator.of(sheetCtx).pop(),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 16),
                          TextField(
                            key: const ValueKey<String>(
                              'profile-nickname-input',
                            ),
                            controller: ctrl,
                            scrollPadding: const EdgeInsets.only(bottom: 96.0),
                            autofocus: true,
                            autocorrect: true,
                            enableSuggestions: true,
                            textInputAction: TextInputAction.done,
                            onChanged: (_) => setSheetState(() {}),
                            onSubmitted: (_) => commitNickname(),
                            decoration: InputDecoration(
                              labelText: uwuLabel(
                                'Megjelenített név / Becenév',
                                enabled: activePrefs.uwuModeEnabled,
                              ),
                              hintText: uwuLabel(
                                'Hagyd üresen a keresztnevedhez',
                                enabled: activePrefs.uwuModeEnabled,
                              ),
                              prefixIcon:
                                  const Icon(Icons.person_outline_rounded),
                              suffixIcon: ctrl.text.isNotEmpty
                                  ? IconButton(
                                      tooltip: uwuLabel(
                                        'Mező törlése',
                                        enabled: activePrefs.uwuModeEnabled,
                                      ),
                                      onPressed: () {
                                        ctrl.clear();
                                        setSheetState(() {});
                                      },
                                      icon: const Icon(
                                        Icons.clear_rounded,
                                        size: 18,
                                      ),
                                    )
                                  : null,
                            ),
                          ),
                          const SizedBox(height: 18),
                          Row(
                            children: [
                              if (hasSavedNickname)
                                TextButton.icon(
                                  key: const ValueKey<String>(
                                    'profile-nickname-clear-btn',
                                  ),
                                  onPressed: () => commitNickname(''),
                                  icon: Icon(
                                    Icons.delete_outline_rounded,
                                    size: 17,
                                    color: scheme.error,
                                  ),
                                  label: Text(
                                    uwuLabel(
                                      'Törlés',
                                      enabled: activePrefs.uwuModeEnabled,
                                    ),
                                    style: TextStyle(color: scheme.error),
                                  ),
                                ),
                              const Spacer(),
                              TextButton(
                                onPressed: () => Navigator.of(sheetCtx).pop(),
                                child: Text(
                                  uwuLabel(
                                    'Mégse',
                                    enabled: activePrefs.uwuModeEnabled,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              RealGlassActionButton(
                                prefs: activePrefs,
                                buttonKey: const ValueKey<String>(
                                  'profile-nickname-save-btn',
                                ),
                                onTap: () => commitNickname(),
                                borderRadius: 999,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 9,
                                ),
                                tintColor:
                                    scheme.primary.withValues(alpha: 0.32),
                                fallback: FilledButton(
                                  key: const ValueKey<String>(
                                    'profile-nickname-save-btn',
                                  ),
                                  onPressed: () => commitNickname(),
                                  child: Text(
                                    uwuLabel(
                                      'Mentés',
                                      enabled: activePrefs.uwuModeEnabled,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  uwuLabel(
                                    'Mentés',
                                    enabled: activePrefs.uwuModeEnabled,
                                  ),
                                  style: TextStyle(
                                    color: scheme.onSurface,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (closeMode.showBottomButton) ...[
                            const SizedBox(height: 12),
                            PopupBottomCloseButton(
                              onTap: () => Navigator.of(sheetCtx).pop(),
                              uwuEnabled: activePrefs.uwuModeEnabled,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
            },
          ),
        );
      },
    );
  }

  Future<void> _openAvatarOptionsPopup(
    UserProfilePrefs activePrefs,
    File? currentPhotoFile,
  ) async {
    HapticFeedback.selectionClick();
    final action = await showFloatingGlassSheet<String>(
      context: context,
      prefs: activePrefs,
      builder: (sheetCtx) {
        final theme = Theme.of(sheetCtx);
        final scheme = theme.colorScheme;
        final isDark = theme.brightness == Brightness.dark;
        final closeMode = activePrefs.modalCloseMode;
        final hasPhoto = currentPhotoFile != null;

        return ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: FrostedBottomSheetSurface(
            key: const ValueKey<String>('profile-avatar-options-sheet'),
            prefs: activePrefs,
            showDragHandle: true,
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.photo_camera_rounded,
                        size: 20,
                        color: scheme.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        uwuLabel(
                          'Profilkép',
                          enabled: activePrefs.uwuModeEnabled,
                        ),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    if (closeMode.showTopX) ...[
                      const SizedBox(width: 8),
                      PopupTopCloseButton(
                        onTap: () => Navigator.of(sheetCtx).pop(),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 16),
                TactileBounce(
                  key: const ValueKey<String>('profile-avatar-pick-btn'),
                  pressedScale: 0.98,
                  onTap: () => Navigator.of(sheetCtx).pop('pick'),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 13,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(
                        alpha: isDark ? 0.14 : 0.10,
                      ),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: scheme.primary.withValues(alpha: 0.30),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.add_photo_alternate_rounded,
                          color: scheme.primary,
                          size: 21,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            uwuLabel(
                              'Új profilkép választása',
                              enabled: activePrefs.uwuModeEnabled,
                            ),
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: scheme.primary,
                        ),
                      ],
                    ),
                  ),
                ),
                if (hasPhoto) ...[
                  const SizedBox(height: 10),
                  TactileBounce(
                    key: const ValueKey<String>('profile-avatar-delete-btn'),
                    pressedScale: 0.98,
                    onTap: () => Navigator.of(sheetCtx).pop('delete'),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 13,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.error.withValues(
                          alpha: isDark ? 0.14 : 0.08,
                        ),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: scheme.error.withValues(alpha: 0.30),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.delete_outline_rounded,
                            color: scheme.error,
                            size: 21,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              uwuLabel(
                                'Jelenlegi kép törlése',
                                enabled: activePrefs.uwuModeEnabled,
                              ),
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: scheme.error,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                if (closeMode.showBottomButton) ...[
                  const SizedBox(height: 14),
                  PopupBottomCloseButton(
                    onTap: () => Navigator.of(sheetCtx).pop(),
                    label: 'Mégse',
                    uwuEnabled: activePrefs.uwuModeEnabled,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );

    if (!mounted || action == null) return;
    if (action == 'pick') {
      await _pickCustomPhoto(activePrefs);
    } else if (action == 'delete') {
      final currentKey =
          TokenStorageService.accountKeyForSession(widget.session);
      _applyPrefs(activePrefs.withAccountPhotoPath(currentKey, null));
    }
  }

  Future<void> _pickCustomPhoto(UserProfilePrefs activePrefs) async {
    try {
      final picked = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 720,
        maxHeight: 720,
        imageQuality: 88,
      );
      if (!mounted) return;
      if (picked != null && picked.path.isNotEmpty) {
        final currentKey =
            TokenStorageService.accountKeyForSession(widget.session);
        String resolvedPath = picked.path;
        try {
          final docs = await getApplicationDocumentsDirectory();
          final safeKey = currentKey.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
          final ext = picked.path.contains('.')
              ? picked.path.split('.').last.toLowerCase()
              : 'jpg';
          final dest = File(
            '${docs.path}/profile_avatar_${safeKey}_${DateTime.now().millisecondsSinceEpoch}.$ext',
          );
          await File(picked.path).copy(dest.path);
          resolvedPath = dest.path;
        } catch (_) {}
        if (!mounted) return;
        _avatarFileExistsCache[resolvedPath] = true;
        _applyPrefs(activePrefs.withAccountPhotoPath(currentKey, resolvedPath));
      }
    } catch (e) {
      if (!mounted) return;
      TintaToast.error(context, 'Nem sikerült betölteni a képet: $e');
    }
  }

  File? _resolveValidPhotoFile(UserProfilePrefs prefs, {String? accountKey}) {
    if (prefs.demoModeEnabled) return null;
    final path = accountKey != null
        ? prefs.photoPathForAccount(accountKey)
        : prefs.customPhotoPath;
    return _resolveCachedExistingPhotoFile(path);
  }

  Widget _buildProfileActionIconCard({
    required Key cardKey,
    required VoidCallback onTap,
    required Color cardBg,
    required Color cardBorder,
    required IconData icon,
    required Color iconTint,
    required String label,
    required String statusText,
    Color? statusTextColor,
    Color? statusBgColor,
    Color? statusBorderColor,
    Key? statusBadgeKey,
    bool showUnreadDot = false,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final iconBorderColor = isDark
        ? iconTint.withValues(alpha: 0.24)
        : iconTint.withValues(alpha: 0.20);
    final resolvedStatusBg = statusBgColor ??
        (isDark
            ? Colors.white.withValues(alpha: 0.06)
            : Colors.black.withValues(alpha: 0.05));
    final resolvedStatusFg =
        statusTextColor ?? scheme.onSurface.withValues(alpha: 0.68);
    final resolvedStatusBorder = statusBorderColor ??
        (isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.06));

    return TactileBounce(
      key: cardKey,
      pressedScale: 0.96,
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 13),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: OledTheme.cardRadius,
          border: Border.all(color: cardBorder, width: 1.0),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: iconTint.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: iconBorderColor, width: 1.0),
                  ),
                  child: Icon(icon, size: 21, color: iconTint),
                ),
                if (showUnreadDot)
                  Positioned(
                    top: -2,
                    right: -2,
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: const Color(0xFFFF5252),
                        shape: BoxShape.circle,
                        border: Border.all(color: cardBg, width: 1.6),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w800,
                color: scheme.onSurface,
                letterSpacing: -0.1,
              ),
            ),
            const SizedBox(height: 5),
            Container(
              key: statusBadgeKey,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
              decoration: BoxDecoration(
                color: resolvedStatusBg,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: resolvedStatusBorder, width: 0.8),
              ),
              child: Text(
                statusText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: resolvedStatusFg,
                  height: 1.15,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final activePrefs =
        AppProvidersScope.maybeOf(context)?.settings.prefs ?? _prefs;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final avatarAccent = activePrefs.christmasModeEnabled
        ? OledTheme.christmasRedDark
        : scheme.primary;
    final isDemo = activePrefs.demoModeEnabled;
    final currentKey = TokenStorageService.accountKeyForSession(widget.session);
    final photoFile = _resolveValidPhotoFile(activePrefs, accountKey: currentKey);
    final scope = AppProvidersScope.maybeOf(context);
    final settings = scope?.settings;
    final savedAccounts = settings?.savedAccounts ?? const <SavedKretaAccount>[];
    final otherAccounts = savedAccounts
        .where((a) => a.accountKey != currentKey)
        .toList(growable: false);
    final secondaryAccount =
        (!isDemo && otherAccounts.isNotEmpty && settings?.onSwitchAccount != null)
            ? otherAccounts.first
            : null;
    final secondaryPhoto = secondaryAccount != null
        ? _resolveValidPhotoFile(
            activePrefs,
            accountKey: secondaryAccount.accountKey,
          )
        : null;
    final secondaryLabel = secondaryAccount == null
        ? ''
        : (activePrefs.nicknameForAccount(secondaryAccount.accountKey) ??
            secondaryAccount.displayLabel);

    final activeNick = activePrefs.nicknameForAccount(currentKey);
    final displayNick = isDemo
        ? (widget.student?.name ?? DemoDataService.demoStudentName)
        : GreetingUtils.resolveDisplayName(
            customNickname: activeNick,
            fullStudentName: widget.student?.name,
          );

    final isRealGlass = TintaLiquidGlassManager.isRealGlassActive(activePrefs);
    final groupedMenuBg = OledTheme.groupedSurface(
      scheme,
      theme.brightness,
      isRealGlass: isRealGlass,
    );
    final groupedMenuBorder = OledTheme.groupedBorder(
      theme.brightness,
      isRealGlass: isRealGlass,
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(
        maxWidth: 560,
        maxHeight: 820.0,
      ),
      child: FrostedBottomSheetSurface(
        key: const ValueKey<String>('profile-floating-sheet-surface'),
        prefs: activePrefs,
        topRadius: 26.0,
        showDragHandle: true,
        includeSafeAreaBottom: true,
        padding: EdgeInsets.zero,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LayoutBuilder(
                  builder: (headerCtx, constraints) {
                    final maxW = constraints.maxWidth.isFinite
                        ? constraints.maxWidth
                        : 320.0;
                    final now = widget.clock?.call() ?? DateTime.now();
                    final seasonalPeriod =
                        TintaWrappedService.activeProfileMenuWrappedPeriod(now);
                    final hasSeasonalPill = seasonalPeriod != null;
                    final avatarTopPad = 14.0;
                    // Vector from center primary avatar (91x91, center at
                    // maxW/2, 45.5 + avatarTopPad) to top-right secondary
                    // avatar (36x36).
                    final swapDx = (maxW * 0.5 - 56.0).clamp(48.0, 220.0);
                    final swapDy = 27.5 + avatarTopPad;
                    final primaryAvatarWidget = GestureDetector(
                      key: const ValueKey<String>('profile-avatar-tap'),
                      onTap: isDemo || _isSwappingAccount
                          ? null
                          : () => _openAvatarOptionsPopup(
                                activePrefs,
                                photoFile,
                              ),
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          SizedBox.square(
                            dimension: 91,
                            child: FittedBox(
                              fit: BoxFit.contain,
                              child: BoomerangBadgeHero(
                                tag: widget.heroTag,
                                child: Container(
                                  padding: const EdgeInsets.all(3),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: avatarAccent,
                                      width: 2.5,
                                    ),
                                  ),
                                  child: isDemo
                                      ? DemoStudentAvatar(
                                          size: 80,
                                          accentColor: avatarAccent,
                                          showClassBadge: true,
                                        )
                                      : CircleAvatar(
                                          radius: 40,
                                          backgroundColor: avatarAccent
                                              .withValues(alpha: 0.2),
                                          backgroundImage: photoFile != null
                                              ? FileImage(photoFile)
                                              : null,
                                          child: photoFile == null
                                              ? Icon(
                                                  Icons.person_rounded,
                                                  color: avatarAccent,
                                                  size: 40,
                                                )
                                              : null,
                                        ),
                                ),
                              ),
                            ),
                          ),
                          if (!isDemo)
                            Positioned(
                              bottom: -2,
                              right: -2,
                              child: _DeferredCameraBadge(
                                backgroundColor: scheme.primary,
                                iconColor: scheme.onPrimary,
                                borderColor: theme.scaffoldBackgroundColor,
                              ),
                            ),
                        ],
                      ),
                    );

                    final secondaryAvatarWidget = secondaryAccount == null
                        ? null
                        : Tooltip(
                            message: uwuLabel(
                              'Váltás: $secondaryLabel',
                              enabled: activePrefs.uwuModeEnabled,
                            ),
                            child: TactileBounce(
                              key: const ValueKey<String>(
                                'profile-quick-switch-btn',
                              ),
                              pressedScale: 0.92,
                              onTap: () => _performBoomerangAccountSwitch(
                                settings,
                                secondaryAccount.accountKey,
                              ),
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Container(
                                    width: 36,
                                    height: 36,
                                    padding: const EdgeInsets.all(2),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color:
                                          scheme.primary.withValues(alpha: 0.16),
                                      border: Border.all(
                                        color: scheme.primary
                                            .withValues(alpha: 0.55),
                                        width: 1.4,
                                      ),
                                    ),
                                    child: CircleAvatar(
                                      radius: 15,
                                      backgroundColor: scheme.primary
                                          .withValues(alpha: 0.20),
                                      backgroundImage: secondaryPhoto != null
                                          ? FileImage(secondaryPhoto)
                                          : null,
                                      child: secondaryPhoto == null
                                          ? Text(
                                              secondaryLabel.isNotEmpty
                                                  ? secondaryLabel
                                                      .characters.first
                                                      .toUpperCase()
                                                  : '?',
                                              style: theme.textTheme.labelMedium
                                                  ?.copyWith(
                                                fontWeight: FontWeight.w900,
                                                color: scheme.primary,
                                              ),
                                            )
                                          : null,
                                    ),
                                  ),
                                  Positioned(
                                    right: -2,
                                    bottom: -2,
                                    child: Container(
                                      width: 16,
                                      height: 16,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: scheme.primary,
                                        border: Border.all(
                                          color: theme.scaffoldBackgroundColor,
                                          width: 1.5,
                                        ),
                                      ),
                                      child: Icon(
                                        Icons.swap_horiz_rounded,
                                        size: 10,
                                        color: scheme.onPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );

                    return AnimatedBuilder(
                      animation: _boomerangSwapCtrl,
                      builder: (_, __) {
                        final t = Curves.easeInOutCubicEmphasized.transform(
                          _boomerangSwapCtrl.value.clamp(0.0, 1.0),
                        );
                        final arc = math.sin(t * math.pi);
                        // Primary avatar boomerangs up-right along upper arc
                        // while shrinking from 91px -> 40px.
                        final primaryOffset = Offset(
                          swapDx * t,
                          -swapDy * t - arc * 26.0,
                        );
                        final primaryScale = 1.0 - 0.56 * t;
                        // Secondary avatar boomerangs down-left along lower arc
                        // while growing from 40px -> 91px into center stage.
                        final secondaryOffset = Offset(
                          -swapDx * t,
                          swapDy * t + arc * 22.0,
                        );
                        final secondaryScale = 1.0 + 1.275 * t;

                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              alignment: Alignment.center,
                              children: [
                                Center(
                                  child: Padding(
                                    padding: EdgeInsets.only(top: avatarTopPad),
                                    child: Transform.translate(
                                      offset: primaryOffset,
                                      child: Transform.scale(
                                        scale: primaryScale,
                                        child: RepaintBoundary(
                                          child: primaryAvatarWidget,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                Positioned(
                                  top: 0,
                                  left: 0,
                                  right: 0,
                                  child: Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.center,
                                    children: [
                                      Tooltip(
                                        message: uwuLabel(
                                          'Hibabejelentés',
                                          enabled: activePrefs.uwuModeEnabled,
                                        ),
                                        child: TactileBounce(
                                          key: const ValueKey<String>(
                                            'profile-header-bug-report-btn',
                                          ),
                                          pressedScale: 0.92,
                                          onTap: () => showBugReportSheet(
                                            context,
                                            student: widget.student,
                                            prefs: activePrefs,
                                          ),
                                          child: Container(
                                            width: 36,
                                            height: 36,
                                            alignment: Alignment.center,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: isDark
                                                  ? Colors.white
                                                      .withValues(alpha: 0.08)
                                                  : Colors.black
                                                      .withValues(alpha: 0.06),
                                              border: Border.all(
                                                color: isDark
                                                    ? Colors.white
                                                        .withValues(alpha: 0.14)
                                                    : Colors.black.withValues(
                                                        alpha: 0.08,
                                                      ),
                                                width: 0.9,
                                              ),
                                            ),
                                            child: Icon(
                                              Icons.bug_report_outlined,
                                              size: 19,
                                              color:
                                                  OledTheme.semanticForeground(
                                                const Color(0xFFF59E0B),
                                                theme.brightness,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Tooltip(
                                            message: uwuLabel(
                                              'Havi Összefoglaló',
                                              enabled:
                                                  activePrefs.uwuModeEnabled,
                                            ),
                                            child: TactileBounce(
                                              key: const ValueKey<String>(
                                                'profile-header-monthly-play-btn',
                                              ),
                                              pressedScale: 0.92,
                                              onTap: () => _launchWrappedPeriod(
                                                TintaWrappedPeriod.monthly,
                                                activePrefs,
                                                now,
                                              ),
                                              child: Container(
                                                width: 36,
                                                height: 36,
                                                alignment: Alignment.center,
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  color: scheme.primary
                                                      .withValues(
                                                    alpha:
                                                        isDark ? 0.20 : 0.14,
                                                  ),
                                                  border: Border.all(
                                                    color: scheme.primary
                                                        .withValues(
                                                      alpha: 0.45,
                                                    ),
                                                    width: 1.0,
                                                  ),
                                                ),
                                                child: Icon(
                                                  Icons.play_arrow_rounded,
                                                  size: 19,
                                                  color: isDark
                                                      ? Colors.white
                                                      : scheme.primary,
                                                ),
                                              ),
                                            ),
                                          ),
                                          if (secondaryAvatarWidget != null) ...[
                                            const SizedBox(width: 6),
                                            Transform.translate(
                                              offset: secondaryOffset,
                                              child: Transform.scale(
                                                scale: secondaryScale,
                                                child: RepaintBoundary(
                                                  child: secondaryAvatarWidget,
                                                ),
                                              ),
                                            ),
                                          ],
                                          if (activePrefs
                                              .modalCloseMode.showTopX) ...[
                                            const SizedBox(width: 6),
                                            PopupTopCloseButton(
                                              key: const ValueKey<String>(
                                                'profile-header-close-btn',
                                              ),
                                              onTap: () =>
                                                  Navigator.of(context).pop(),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            if (hasSeasonalPill) ...[
                              const SizedBox(height: 10),
                              Center(
                                child: TactileBounce(
                                  key: const ValueKey<String>(
                                    'profile-header-seasonal-wrapped-btn',
                                  ),
                                  pressedScale: 0.95,
                                  onTap: () => _launchWrappedPeriod(
                                    seasonalPeriod,
                                    activePrefs,
                                    now,
                                  ),
                                  child: Container(
                                    height: 32,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                    ),
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: scheme.primary.withValues(
                                        alpha: isDark ? 0.20 : 0.14,
                                      ),
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: scheme.primary
                                            .withValues(alpha: 0.45),
                                        width: 1.0,
                                      ),
                                    ),
                                    child: Text(
                                      uwuLabel(
                                        seasonalPeriod ==
                                                TintaWrappedPeriod.semester
                                            ? 'Félévi Wrapped'
                                            : 'Év végi Wrapped',
                                        enabled: activePrefs.uwuModeEnabled,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.labelMedium
                                          ?.copyWith(
                                        color: isDark
                                            ? Colors.white
                                            : scheme.primary,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12.5,
                                        letterSpacing: -0.1,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        );
                      },
                    );
                  },
                ),
                const SizedBox(height: 8),
                Center(
                  child: TactileBounce(
                    key: const ValueKey<String>('profile-name-tap'),
                    pressedScale: 0.97,
                    onTap: isDemo
                        ? null
                        : () => _openNicknameEditorPopup(activePrefs),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              uwuLabel(
                                displayNick,
                                enabled: activePrefs.uwuModeEnabled,
                              ),
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: scheme.onSurface,
                              ),
                            ),
                          ),
                          if (!isDemo) ...[
                            const SizedBox(width: 6),
                            Icon(
                              Icons.edit_rounded,
                              size: 16,
                              color: scheme.onSurface.withValues(alpha: 0.48),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                if (widget.student?.instituteName.isNotEmpty == true) ...[
                  const SizedBox(height: 4),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      uwuLabel(
                        widget.student!.instituteName,
                        enabled: activePrefs.uwuModeEnabled,
                      ),
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        height: 1.28,
                        color: scheme.onSurface.withValues(alpha: 0.65),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                IntrinsicHeight(
                  key: const ValueKey<String>('profile-unified-menu-group'),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.onOpenMessages != null) ...[
                        Expanded(
                          child: _buildMessagesTile(
                            context: context,
                            theme: theme,
                            scheme: scheme,
                            activePrefs: activePrefs,
                            cardBg: groupedMenuBg,
                            cardBorder: groupedMenuBorder,
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: _buildSchoolYearTile(
                          context: context,
                          theme: theme,
                          scheme: scheme,
                          activePrefs: activePrefs,
                          cardBg: groupedMenuBg,
                          cardBorder: groupedMenuBorder,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _buildProfileActionIconCard(
                          cardKey: const ValueKey<String>(
                            'profile-settings-tile',
                          ),
                          onTap: widget.onOpenFullSettings,
                          cardBg: groupedMenuBg,
                          cardBorder: groupedMenuBorder,
                          icon: Icons.settings_rounded,
                          iconTint: scheme.primary,
                          label: uwu(
                            'Beállítások',
                            enabled: activePrefs.uwuModeEnabled,
                          ),
                          statusText: 'v$_appVersion',
                        ),
                      ),
                    ],
                  ),
                ),
              if (activePrefs.modalCloseMode.showBottomButton) ...[
                const SizedBox(height: 14),
                PopupBottomCloseButton(
                  onTap: () => Navigator.of(context).pop(),
                  uwuEnabled: activePrefs.uwuModeEnabled,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _launchWrappedPeriod(
    TintaWrappedPeriod period,
    UserProfilePrefs activePrefs,
    DateTime now,
  ) {
    HapticFeedback.mediumImpact();
    if (widget.onOpenWrapped != null) {
      widget.onOpenWrapped!(period);
      return;
    }
    final acctKey = TokenStorageService.accountKeyForSession(widget.session);
    final completedHwIds =
        AppProvidersScope.maybeOf(context)?.settings.completedHomeworkIds ??
            const <String>{};
    if (period == TintaWrappedPeriod.monthly) {
      unawaited(
        TintaWrappedService.markMonthlyRecapViewed(
          now: now,
          accountKey: acctKey,
        ),
      );
    }
    final stats = TintaWrappedService.computeStats(
      period: period,
      data: widget.dashboardData,
      prefs: activePrefs,
      accountKey: acctKey,
      nowOverride: now,
      allowFallbackMockIfEmpty: activePrefs.demoModeEnabled ||
          (period == TintaWrappedPeriod.monthly &&
              activePrefs.devMonthlyRecapSimulated),
      completedHomeworkIds: completedHwIds,
    );
    final nav = Navigator.of(context, rootNavigator: true);
    nav.pop();
    nav.push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => TintaWrappedScreen(
          stats: stats,
          prefs: activePrefs,
        ),
      ),
    );
  }

  Widget _buildMessagesTile({
    required BuildContext context,
    required ThemeData theme,
    required ColorScheme scheme,
    required UserProfilePrefs activePrefs,
    required Color cardBg,
    required Color cardBorder,
  }) {
    final unread = widget.unreadMessagesCount;
    final uwuOn = activePrefs.uwuModeEnabled;
    final hasUnread = unread > 0;
    const unreadRed = Color(0xFFFF5252);
    final unreadFg = OledTheme.semanticForeground(unreadRed, theme.brightness);
    final statusText = hasUnread
        ? uwuLabel(unread > 99 ? '99+ új' : '$unread új', enabled: uwuOn)
        : uwuLabel('Beérkezett', enabled: uwuOn);

    return _buildProfileActionIconCard(
      cardKey: const ValueKey<String>('profile-messages-tile'),
      onTap: () => widget.onOpenMessages?.call(),
      cardBg: cardBg,
      cardBorder: cardBorder,
      icon: hasUnread
          ? Icons.mark_email_unread_rounded
          : Icons.mail_outline_rounded,
      iconTint: scheme.primary,
      label: uwu('Üzenetek', enabled: uwuOn),
      statusText: statusText,
      statusBadgeKey: hasUnread
          ? const ValueKey<String>('profile-messages-unread-badge')
          : null,
      statusTextColor: hasUnread ? unreadFg : null,
      statusBgColor:
          hasUnread ? unreadRed.withValues(alpha: 0.16) : null,
      statusBorderColor:
          hasUnread ? unreadRed.withValues(alpha: 0.30) : null,
      showUnreadDot: hasUnread,
    );
  }

  Widget _buildSchoolYearTile({
    required BuildContext context,
    required ThemeData theme,
    required ColorScheme scheme,
    required UserProfilePrefs activePrefs,
    required Color cardBg,
    required Color cardBorder,
  }) {
    final now = DateTime.now();
    final schedule = _schoolYearSchedule;
    final countdownTarget = schedule != null
        ? SchoolYearScheduleService.instance.resolveCountdownEvent(
            schedule,
            now,
            pinnedEventId: _pinnedCountdownEventId,
          )
        : null;
    final targetEv = countdownTarget ??
        schedule?.activeEventOn(now) ??
        schedule?.nextUpcomingEvent(now);
    String statusText = 'Naptár';
    if (targetEv != null) {
      if (targetEv.isOngoingOn(now)) {
        statusText = '${targetEv.daysRemaining(now)} nap';
      } else {
        final days = targetEv.daysUntil(now);
        statusText = days == 0 ? 'Ma' : '$days nap';
      }
    }
    const emerald = Color(0xFF10B981);
    final emeraldFg = OledTheme.semanticForeground(emerald, theme.brightness);

    return _buildProfileActionIconCard(
      cardKey: const ValueKey<String>('profile-school-year-tile'),
      onTap: () {
        Navigator.of(context)
            .push(
              SmoothSharedAxisRoute(
                page: SchoolYearScheduleScreen(
                  student: widget.student,
                  instituteCode: _effectiveInstituteCode,
                  prefs: activePrefs,
                ),
              ),
            )
            .then((_) {
          if (mounted) {
            unawaited(_loadSchoolYearPreview());
          }
        });
      },
      cardBg: cardBg,
      cardBorder: cardBorder,
      icon: Icons.calendar_today_rounded,
      iconTint: emeraldFg,
      label: uwu('Tanév rendje', enabled: activePrefs.uwuModeEnabled),
      statusText: uwuLabel(statusText, enabled: activePrefs.uwuModeEnabled),
      statusTextColor: targetEv != null ? emeraldFg : null,
      statusBgColor: targetEv != null
          ? emeraldFg.withValues(alpha: 0.14)
          : null,
      statusBorderColor: targetEv != null
          ? emeraldFg.withValues(alpha: 0.26)
          : null,
    );
  }
}

/// Fades/scales in the small camera icon badge ONLY after the route transition
/// (and Hero profile avatar flight) completes, and hides it immediately on
/// route reverse so it never glitches, detaches, or distorts during Hero flight.
class _DeferredCameraBadge extends StatefulWidget {
  final Color backgroundColor;
  final Color iconColor;
  final Color borderColor;

  const _DeferredCameraBadge({
    required this.backgroundColor,
    required this.iconColor,
    required this.borderColor,
  });

  @override
  State<_DeferredCameraBadge> createState() => _DeferredCameraBadgeState();
}

class _DeferredCameraBadgeState extends State<_DeferredCameraBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _revealCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 160),
  );
  Animation<double>? _routeAnim;
  bool _routeOffstage = false;

  bool get _isRouteReady {
    if (_routeOffstage) return false;
    final anim = _routeAnim;
    if (anim == null) return true;
    return anim.status == AnimationStatus.completed && anim.value >= 0.9999;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    final nextAnim = route?.animation;
    _routeOffstage = route?.offstage ?? false;
    if (_routeAnim != nextAnim) {
      _routeAnim?.removeStatusListener(_onRouteStatusChanged);
      _routeAnim?.removeListener(_onRouteValueChanged);
      _routeAnim = nextAnim;
      _routeAnim?.addStatusListener(_onRouteStatusChanged);
      _routeAnim?.addListener(_onRouteValueChanged);
    }
    _syncRevealToRoute();
  }

  void _onRouteStatusChanged(AnimationStatus _) => _syncRevealToRoute();

  void _onRouteValueChanged() => _syncRevealToRoute();

  void _syncRevealToRoute() {
    if (!mounted) return;
    if (_isRouteReady) {
      if (_routeAnim == null) {
        _revealCtrl.value = 1.0;
      } else if (!_revealCtrl.isCompleted && !_revealCtrl.isAnimating) {
        _revealCtrl.forward(from: 0.0);
      }
    } else if (_revealCtrl.isAnimating || _revealCtrl.value != 0.0) {
      _revealCtrl.reset();
    }
  }

  @override
  void dispose() {
    _routeAnim?.removeStatusListener(_onRouteStatusChanged);
    _routeAnim?.removeListener(_onRouteValueChanged);
    _revealCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final badge = Container(
      key: const ValueKey<String>('profile-avatar-camera-badge'),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: widget.backgroundColor,
        shape: BoxShape.circle,
        border: Border.all(
          color: widget.borderColor,
          width: 2,
        ),
      ),
      child: Icon(
        Icons.photo_camera_rounded,
        size: 14,
        color: widget.iconColor,
      ),
    );
    final route = ModalRoute.of(context);
    _routeOffstage = route?.offstage ?? false;
    final routeAnim = _routeAnim;
    if (routeAnim == null) {
      return badge;
    }
    return AnimatedBuilder(
      animation: Listenable.merge([routeAnim, _revealCtrl]),
      builder: (context, child) {
        if (!_isRouteReady) {
          return const SizedBox.shrink();
        }
        final t = _revealCtrl.value.clamp(0.0, 1.0);
        if (t <= 0.001) {
          return const SizedBox.shrink();
        }
        return Opacity(
          opacity: Curves.easeOutCubic.transform(t),
          child: Transform.scale(
            scale: kSubtleBoomerangCurve.transform(t),
            child: child,
          ),
        );
      },
      child: badge,
    );
  }
}
