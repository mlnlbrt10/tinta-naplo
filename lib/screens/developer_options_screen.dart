import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/kreta_auth_config.dart';
import '../providers/app_providers.dart';
import '../services/demo_data_service.dart';
import '../services/dynamic_icon_service.dart';
import '../services/github_updater_service.dart';
import '../services/grade_streak_service.dart';
import '../services/held_lessons_service.dart';
import '../services/home_widget_sync_service.dart';
import '../services/kreta_client.dart';
import '../services/kreta_notification_service.dart';
import '../services/menetrend_service.dart';
import '../services/tinta_wrapped_service.dart';
import '../services/token_storage_service.dart';
import '../services/wear_sync_service.dart';
import '../theme/custom_skin_config.dart';
import '../theme/oled_theme.dart';
import '../utils/mommy_helper.dart';
import '../utils/platform_support.dart';
import '../utils/uwu_helper.dart';
import '../widgets/animation_helpers.dart';
import '../widgets/christmas_snowfall_overlay.dart';
import '../widgets/glass_card.dart';
import '../widgets/grade_streak_widgets.dart';
import '../widgets/real_liquid_glass.dart';
import '../widgets/tinta_liquid_glass.dart';
import '../widgets/tinta_toast.dart';
import 'tinta_wrapped_screen.dart';

/// Shared rounded icon bubble matching the Tinta Napló landing page aesthetic
/// (`width: 40, height: 40`, `BorderRadius.circular(13)`, subtle tint, `1px` border).
class DeveloperIconBubble extends StatelessWidget {
  final IconData icon;
  final Color accentColor;
  final double size;

  const DeveloperIconBubble({
    super.key,
    required this.icon,
    required this.accentColor,
    this.size = 40,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.14),
        shape: BoxShape.circle,
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.08)
              : theme.colorScheme.onSurface.withValues(alpha: 0.10),
          width: 1,
        ),
      ),
      child: Icon(icon, size: 20, color: accentColor),
    );
  }
}

class _DevSectionHeader extends StatelessWidget {
  final String title;
  final IconData? icon;

  const _DevSectionHeader(this.title, {this.icon});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13.5, color: scheme.primary),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: Text(
              uwuLabel(title.toUpperCase()),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.9,
                color: scheme.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Developer Options menu grouped into collapsible sections.
/// Password-locked Testing Tools live inside [DeveloperSystemCacheSubPage].
class DeveloperOptionsMenuList extends StatefulWidget {
  final UserProfilePrefs prefs;
  final ValueChanged<UserProfilePrefs> onPrefsChanged;
  final Future<Uint8List?> Function()? customImagePicker;
  final Future<Directory> Function()? backdropDirectoryProvider;
  final TokenStorageService? tokenStorage;
  final KretaClient? kretaClient;
  final WearSyncService? wearSyncService;
  final DashboardData? dashboardData;

  const DeveloperOptionsMenuList({
    super.key,
    required this.prefs,
    required this.onPrefsChanged,
    this.customImagePicker,
    this.backdropDirectoryProvider,
    this.tokenStorage,
    this.kretaClient,
    this.wearSyncService,
    this.dashboardData,
  });

  @override
  State<DeveloperOptionsMenuList> createState() =>
      _DeveloperOptionsMenuListState();
}

class _DeveloperOptionsMenuListState extends State<DeveloperOptionsMenuList> {
  void _pushSubPage(BuildContext context, Widget page) {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      SmoothSharedAxisRoute(page: page),
    );
  }

  Future<void> _clearHeldLessonsCache(BuildContext context) async {
    HapticFeedback.lightImpact();
    try {
      final storage = widget.tokenStorage ?? const TokenStorageService();
      final session = await storage.loadSession();
      if (session != null) {
        await HeldLessonsService.instance.clearCacheForSession(session);
      }
      if (!context.mounted) return;
      TintaToast.success(
        context,
        uwu('Megtartott órák gyorsítótára törölve'),
      );
    } catch (_) {
      if (!context.mounted) return;
      TintaToast.error(
        context,
        uwu('Nem sikerült törölni a megtartott órák cache-ét'),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefs = widget.prefs;
    final onPrefsChanged = widget.onPrefsChanged;
    final customImagePicker = widget.customImagePicker;
    final backdropDirectoryProvider = widget.backdropDirectoryProvider;
    final tokenStorage = widget.tokenStorage;
    final kretaClient = widget.kretaClient;
    final wearSyncService = widget.wearSyncService;
    final dashboardData = widget.dashboardData;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final appearanceActive = prefs.uwuModeEnabled ||
        prefs.devMommyModeEnabled ||
        prefs.customSkinEnabled ||
        prefs.fitymaModeEnabled;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Diagnosztika és naplók
        _DevCollapsibleSection(
          key: const ValueKey<String>('dev-section-diagnostics'),
          prefs: prefs,
          icon: Icons.monitor_heart_outlined,
          accent: const Color(0xFF38BDF8),
          title: uwu('Diagnosztika és naplók'),
          subtitle: uwu('KRÉTA hitelesítés, API diagnosztika és hibanaplók'),
          initiallyExpanded: true,
          children: [
            _DeveloperCategoryCard(
              key: const ValueKey<String>('dev-hub-tile-auth'),
              prefs: prefs,
              icon: Icons.verified_user_outlined,
              accent: const Color(0xFF38BDF8),
              title: uwu('KRÉTA Auth és Hálózat'),
              subtitle: uwu('Token állapot, frissítés teszt és API diagnosztika'),
              statusBadge: prefs.demoModeEnabled ? 'Demó' : null,
              onTap: () => _pushSubPage(
                context,
                DeveloperAuthNetworkSubPage(
                  initialPrefs: prefs,
                  tokenStorage: tokenStorage,
                  kretaClient: kretaClient,
                ),
              ),
            ),
            _DeveloperCategoryCard(
              key: const ValueKey<String>('dev-hub-tile-system'),
              prefs: prefs,
              icon: Icons.memory_rounded,
              accent: OledTheme.uwuPastelLavender,
              title: uwu('Rendszer, Cache és Naplók'),
              subtitle: uwu(
                isIOSPlatform
                    ? 'Verzió, OS telemetria és karbantartás'
                    : 'Verzió, OS telemetria, OTA előnézet és karbantartás',
              ),
              onTap: () => _pushSubPage(
                context,
                DeveloperSystemCacheSubPage(
                  initialPrefs: prefs,
                  onPrefsChanged: onPrefsChanged,
                  tokenStorage: tokenStorage,
                  kretaClient: kretaClient,
                  dashboardData: dashboardData,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // 2. Gyorsítótár és szinkronizáció
        _DevCollapsibleSection(
          key: const ValueKey<String>('dev-section-cache-sync'),
          prefs: prefs,
          icon: Icons.sync_rounded,
          accent: const Color(0xFFF59E0B),
          title: uwu('Gyorsítótár és szinkronizáció'),
          subtitle: uwu('Óraszám cache, Wear OS, MenetrendGO és külső eszközök'),
          initiallyExpanded: true,
          children: [
            if (isAndroidPlatform)
              _DeveloperCategoryCard(
                key: const ValueKey<String>('dev-hub-tile-integrations'),
                prefs: prefs,
                icon: Icons.watch_rounded,
                accent: const Color(0xFFF59E0B),
                title: uwu('Wear OS és Külső Integrációk'),
                subtitle: uwu('Okosóra szinkron állapot és MenetrendGO'),
                onTap: () => _pushSubPage(
                  context,
                  DeveloperIntegrationsSubPage(
                    initialPrefs: prefs,
                    onPrefsChanged: onPrefsChanged,
                    tokenStorage: tokenStorage,
                    wearSyncService: wearSyncService,
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: RealGlassActionButton(
                buttonKey:
                    const ValueKey<String>('dev-clear-held-lessons-cache-btn'),
                prefs: prefs,
                expandWidth: true,
                borderRadius: 14,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                onTap: () => _clearHeldLessonsCache(context),
                fallback: OutlinedButton.icon(
                  key: const ValueKey<String>('dev-clear-held-lessons-cache-btn'),
                  onPressed: () => _clearHeldLessonsCache(context),
                  icon: const Icon(Icons.event_repeat_rounded, size: 17),
                  label: Text(
                    uwu('Megtartott órák (Hiányzások) cache törlése'),
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.event_repeat_rounded,
                      size: 17,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        uwu('Megtartott órák (Hiányzások) cache törlése'),
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // 3. Kísérleti funkciók
        _DevCollapsibleSection(
          key: const ValueKey<String>('dev-section-experimental'),
          prefs: prefs,
          icon: Icons.science_outlined,
          accent: const Color(0xFF22C55E),
          title: uwu('Kísérleti funkciók'),
          subtitle: uwu(
            isIOSPlatform
                ? 'Kártyapakli és megjelenési opciók'
                : 'Valódi Liquid Glass shader, CSS skin és saját háttérkép',
          ),
          initiallyExpanded: true,
          children: [
            if (!isIOSPlatform)
              _DevRealLiquidGlassToggleCard(
                prefs: prefs,
                onPrefsChanged: onPrefsChanged,
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: TintaSwitchListTile(
                key: const ValueKey<String>('dev-stacked-home-tiles-switch'),
                contentPadding: EdgeInsets.zero,
                activeThumbColor: scheme.primary,
                title: Text(
                  uwu('Kártyapakli a Főoldalon'),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
                subtitle: Text(
                  uwu(
                    'Kompakt, lapozható felső összefoglaló kártyák a Főoldalon',
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurface.withValues(alpha: 0.68),
                  ),
                ),
                value: prefs.devStackedHomeTilesEnabled,
                onChanged: (val) {
                  HapticFeedback.mediumImpact();
                  _applyDevPrefs(
                    context,
                    nextPrefs: prefs.withDevStackedHomeTilesEnabled(val),
                    onPrefsChanged: onPrefsChanged,
                  );
                },
              ),
            ),
            _DeveloperCategoryCard(
              key: const ValueKey<String>('dev-hub-tile-appearance'),
              prefs: prefs,
              icon: Icons.palette_outlined,
              accent: scheme.primary,
              title: uwu('Megjelenés és UI'),
              subtitle: uwu(
                isIOSPlatform
                    ? 'Kísérleti szöveg és elnevezés opciók'
                    : 'Saját háttérkép, egyéni CSS skin és kísérleti módok',
              ),
              statusBadge: appearanceActive ? 'Aktív' : null,
              onTap: () => _pushSubPage(
                context,
                DeveloperAppearanceSubPage(
                  initialPrefs: prefs,
                  onPrefsChanged: onPrefsChanged,
                  customImagePicker: customImagePicker,
                  backdropDirectoryProvider: backdropDirectoryProvider,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Clean, consistently spaced collapsible section container for Developer Options.
class _DevCollapsibleSection extends StatefulWidget {
  final UserProfilePrefs prefs;
  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;
  final bool initiallyExpanded;
  final List<Widget> children;

  const _DevCollapsibleSection({
    super.key,
    required this.prefs,
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.initiallyExpanded,
    required this.children,
  });

  @override
  State<_DevCollapsibleSection> createState() => _DevCollapsibleSectionState();
}

class _DevCollapsibleSectionState extends State<_DevCollapsibleSection> {
  late bool _expanded = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fgAccent = OledTheme.semanticForeground(
      widget.accent,
      theme.brightness,
    );

    final isRealGlass = TintaLiquidGlassManager.isRealGlassActive(widget.prefs);
    final groupBg = OledTheme.groupedSurface(
      scheme,
      theme.brightness,
      isRealGlass: isRealGlass,
    );
    final groupBorder = OledTheme.groupedBorder(
      theme.brightness,
      isRealGlass: isRealGlass,
    );
    final insetDividerColor = OledTheme.groupedDivider(theme.brightness);

    return Container(
      decoration: BoxDecoration(
        color: groupBg,
        borderRadius: OledTheme.cardRadius,
        border: Border.all(color: groupBorder, width: 1.0),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(19),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _expanded = !_expanded);
                },
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      DeveloperIconBubble(
                        icon: widget.icon,
                        accentColor: fgAccent,
                        size: 38,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.title,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                fontSize: 14.5,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              widget.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurface.withValues(alpha: 0.65),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      AnimatedRotation(
                        turns: _expanded ? 0.5 : 0.0,
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        child: Icon(
                          Icons.expand_more_rounded,
                          color: scheme.onSurface.withValues(alpha: 0.65),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              AnimatedCrossFade(
                firstChild: const SizedBox.shrink(),
                secondChild: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Divider(height: 1, color: insetDividerColor),
                    for (int i = 0; i < widget.children.length; i++) ...[
                      if (i > 0)
                        Padding(
                          padding: const EdgeInsets.only(left: 58, right: 14),
                          child: Container(
                            height: 1,
                            color: insetDividerColor,
                          ),
                        ),
                      widget.children[i],
                    ],
                  ],
                ),
                crossFadeState: _expanded
                    ? CrossFadeState.showSecond
                    : CrossFadeState.showFirst,
                duration: const Duration(milliseconds: 200),
                sizeCurve: Curves.easeOutCubic,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DevRealLiquidGlassToggleCard extends StatelessWidget {
  final UserProfilePrefs prefs;
  final ValueChanged<UserProfilePrefs> onPrefsChanged;

  const _DevRealLiquidGlassToggleCard({
    required this.prefs,
    required this.onPrefsChanged,
  });

  void _updateTuning({
    double? refraction,
    double? chromaticAberration,
    double? blur,
    double? lightIntensity,
  }) {
    final nextPrefs = prefs.withDevLiquidGlassTuning(
      refraction: refraction,
      chromaticAberration: chromaticAberration,
      blur: blur,
      lightIntensity: lightIntensity,
    );
    TintaLiquidGlassManager.syncTuning(
      LiquidGlassTuning.fromJson(nextPrefs.devLiquidGlassTuningMap),
    );
    onPrefsChanged(nextPrefs);
  }

  Widget _buildTuningSlider({
    required BuildContext context,
    required Key sliderKey,
    required String label,
    required String formattedValue,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                uwu(label),
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface.withValues(alpha: 0.86),
                ),
              ),
            ),
            Text(
              formattedValue,
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: scheme.primary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        LiquidGlassSlider(
          key: sliderKey,
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          prefs: prefs,
          onChanged: onChanged,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isSupported = TintaLiquidGlassManager.isShaderSupported;
    final accent = isSupported ? const Color(0xFF38BDF8) : const Color(0xFFF59E0B);
    final fgAccent = OledTheme.semanticForeground(accent, theme.brightness);
    final tuning = LiquidGlassTuning.fromJson(prefs.devLiquidGlassTuningMap);

    return Padding(
      key: const ValueKey<String>('dev-real-liquid-glass-card'),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              DeveloperIconBubble(
                icon: Icons.blur_on_rounded,
                accentColor: fgAccent,
                size: 38,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      uwu('Valódi Liquid Glass'),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      uwu(
                        'Valódi Impeller fénytörés és rugalmas fizika (liquid_glass_renderer + FakeGlass fallback)',
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurface.withValues(alpha: 0.70),
                        fontSize: 11.5,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              LiquidGlassToggle(
                key: const ValueKey<String>('dev-real-liquid-glass-switch'),
                value: prefs.devRealLiquidGlassEnabled,
                prefs: prefs,
                onChanged: (enabled) {
                  HapticFeedback.selectionClick();
                  if (enabled) {
                    unawaited(TintaLiquidGlassManager.precache());
                  }
                  var next = prefs.withDevRealLiquidGlassEnabled(enabled);
                  if (enabled && !next.liquidGlassEnabled) {
                    next = next.copyWith(liquidGlassEnabled: true);
                  }
                  TintaLiquidGlassManager.syncTuning(
                    LiquidGlassTuning.fromJson(next.devLiquidGlassTuningMap),
                  );
                  onPrefsChanged(next);
                  TintaToast.info(
                    context,
                    uwu(
                      enabled
                          ? 'Valódi Liquid Glass engedélyezve'
                          : 'Valódi Liquid Glass kikapcsolva',
                    ),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              Container(
                key: const ValueKey<String>(
                  'dev-real-liquid-glass-support-badge',
                ),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                decoration: BoxDecoration(
                  color: OledTheme.semanticBadgeBg(accent, theme.brightness),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: OledTheme.semanticBadgeBorder(
                      accent,
                      theme.brightness,
                    ),
                    width: 0.9,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isSupported
                          ? Icons.check_circle_rounded
                          : Icons.info_outline_rounded,
                      size: 13,
                      color: fgAccent,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      uwu(
                        isSupported
                            ? 'Impeller Shader: Aktív'
                            : 'FakeGlass Fallback (Impeller nem támogatott)',
                      ),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: fgAccent,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (prefs.devRealLiquidGlassEnabled) ...[
            const SizedBox(height: 12),
            Divider(
              height: 1,
              color: theme.dividerColor.withValues(alpha: 0.40),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    uwu('Élő optikai finomhangolás'),
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                    ),
                  ),
                ),
                RealGlassActionButton(
                  buttonKey: const ValueKey<String>('dev-lg-tuning-reset'),
                  prefs: prefs,
                  borderRadius: 999,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  onTap: tuning.isDefault
                      ? null
                      : () {
                          HapticFeedback.selectionClick();
                          _updateTuning(
                            refraction: LiquidGlassTuning.defaultRefraction,
                            chromaticAberration:
                                LiquidGlassTuning.defaultChromaticAberration,
                            blur: LiquidGlassTuning.defaultBlur,
                            lightIntensity:
                                LiquidGlassTuning.defaultLightIntensity,
                          );
                        },
                  fallback: TextButton.icon(
                    key: const ValueKey<String>('dev-lg-tuning-reset'),
                    onPressed: tuning.isDefault
                        ? null
                        : () {
                            HapticFeedback.selectionClick();
                            _updateTuning(
                              refraction: LiquidGlassTuning.defaultRefraction,
                              chromaticAberration:
                                  LiquidGlassTuning.defaultChromaticAberration,
                              blur: LiquidGlassTuning.defaultBlur,
                              lightIntensity:
                                  LiquidGlassTuning.defaultLightIntensity,
                            );
                          },
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                    ),
                    icon: const Icon(Icons.restart_alt_rounded, size: 15),
                    label: Text(
                      uwu('Visszaállítás'),
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.restart_alt_rounded,
                        size: 15,
                        color: tuning.isDefault
                            ? scheme.onSurface.withValues(alpha: 0.35)
                            : scheme.primary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        uwu('Visszaállítás'),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: tuning.isDefault
                              ? scheme.onSurface.withValues(alpha: 0.35)
                              : scheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            _buildTuningSlider(
              context: context,
              sliderKey: const ValueKey<String>('dev-lg-slider-refraction'),
              label: 'Thickness / Refraction',
              formattedValue: '${tuning.refraction.toStringAsFixed(1)} px',
              value: tuning.refraction,
              min: LiquidGlassTuning.minRefraction,
              max: LiquidGlassTuning.maxRefraction,
              divisions: 60,
              onChanged: (v) => _updateTuning(refraction: v),
            ),
            const SizedBox(height: 4),
            _buildTuningSlider(
              context: context,
              sliderKey: const ValueKey<String>('dev-lg-slider-dispersion'),
              label: 'Chromatic Aberration',
              formattedValue: '${(tuning.chromaticAberration * 100).round()}%',
              value: tuning.chromaticAberration,
              min: LiquidGlassTuning.minChromaticAberration,
              max: LiquidGlassTuning.maxChromaticAberration,
              divisions: 20,
              onChanged: (v) => _updateTuning(chromaticAberration: v),
            ),
            const SizedBox(height: 4),
            _buildTuningSlider(
              context: context,
              sliderKey: const ValueKey<String>('dev-lg-slider-blur'),
              label: 'Blur',
              formattedValue: '${tuning.blur.toStringAsFixed(1)} σ',
              value: tuning.blur,
              min: LiquidGlassTuning.minBlur,
              max: LiquidGlassTuning.maxBlur,
              divisions: 40,
              onChanged: (v) => _updateTuning(blur: v),
            ),
            const SizedBox(height: 4),
            _buildTuningSlider(
              context: context,
              sliderKey: const ValueKey<String>('dev-lg-slider-highlight'),
              label: 'Light Intensity',
              formattedValue: '${(tuning.lightIntensity * 100).round()}%',
              value: tuning.lightIntensity,
              min: LiquidGlassTuning.minLightIntensity,
              max: LiquidGlassTuning.maxLightIntensity,
              divisions: 20,
              onChanged: (v) => _updateTuning(lightIntensity: v),
            ),
          ],
        ],
      ),
    );
  }
}

class _DeveloperCategoryCard extends StatelessWidget {
  final UserProfilePrefs prefs;
  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;
  final String? statusBadge;
  final VoidCallback onTap;

  const _DeveloperCategoryCard({
    super.key,
    required this.prefs,
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
    this.statusBadge,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            DeveloperIconBubble(icon: icon, accentColor: accent),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    uwu(title),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    uwu(subtitle),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurface.withValues(alpha: 0.65),
                    ),
                  ),
                ],
              ),
            ),
            if (statusBadge != null) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 3.5,
                ),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  uwuLabel(statusBadge!),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: accent,
                  ),
                ),
              ),
            ],
            const SizedBox(width: 6),
            Icon(
              Icons.chevron_right_rounded,
              color: scheme.onSurface.withValues(alpha: 0.54),
            ),
          ],
        ),
      ),
    );
  }
}

/// Multi-page Developer Options root hub (`Fejlesztői beállítások`).
class DeveloperOptionsHubScreen extends StatelessWidget {
  final UserProfilePrefs prefs;
  final ValueChanged<UserProfilePrefs> onPrefsChanged;
  final Future<Uint8List?> Function()? customImagePicker;
  final Future<Directory> Function()? backdropDirectoryProvider;
  final TokenStorageService? tokenStorage;
  final KretaClient? kretaClient;
  final WearSyncService? wearSyncService;
  final DashboardData? dashboardData;

  const DeveloperOptionsHubScreen({
    super.key,
    required this.prefs,
    required this.onPrefsChanged,
    this.customImagePicker,
    this.backdropDirectoryProvider,
    this.tokenStorage,
    this.kretaClient,
    this.wearSyncService,
    this.dashboardData,
  });

  @override
  Widget build(BuildContext context) {
    final scope = AppProvidersScope.maybeOf(context);
    Widget buildBody(UserProfilePrefs activePrefs) {
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;

      return AdaptiveBackgroundScaffold(
        prefs: activePrefs,
        appBar: buildAdaptiveTransparentAppBar(
          context,
          title: uwu('Fejlesztői beállítások'),
        ),
        body: ListView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          padding: EdgeInsets.fromLTRB(
            16 + MediaQuery.paddingOf(context).left,
            adaptiveAppBarTopPadding(context),
            16 + MediaQuery.paddingOf(context).right,
            36 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            DeveloperOptionsMenuList(
              prefs: activePrefs,
              onPrefsChanged: onPrefsChanged,
              customImagePicker: customImagePicker,
              backdropDirectoryProvider: backdropDirectoryProvider,
              tokenStorage: tokenStorage,
              kretaClient: kretaClient,
              wearSyncService: wearSyncService,
              dashboardData: dashboardData,
            ),
            const SizedBox(height: 18),
            RealGlassActionButton(
              prefs: activePrefs,
              expandWidth: true,
              borderRadius: 18,
              tintColor: const Color(0xFFEF4444),
              padding: const EdgeInsets.symmetric(vertical: 14),
              onTap: () {
                HapticFeedback.lightImpact();
                final next = activePrefs
                    .withDemoMode(false)
                    .withMommyModeUnlocked(false)
                    .withDevMommyModeEnabled(false)
                    .withDevMommyModeTier(MommyModeTier.basic)
                    .withDevStackedHomeTilesEnabled(false)
                    .copyWith(
                      developerModeUnlocked: false,
                      uwuModeEnabled: false,
                    );
                UserProfilePrefs.syncActiveGlobals(next);
                scope?.settings.updatePrefs(next);
                onPrefsChanged(next);
                unawaited(TokenStorageService.saveMommyModeUnlocked(false));
                Navigator.of(context).pop();
                TintaToast.info(
                  context,
                  uwu('Fejlesztői beállítások elrejtve.'),
                );
              },
              fallback: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFEF4444),
                  side: BorderSide(
                    color: const Color(0xFFEF4444).withValues(alpha: 0.45),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: OledTheme.cardRadius,
                  ),
                ),
                onPressed: () {
                  HapticFeedback.lightImpact();
                  final next = activePrefs
                      .withDemoMode(false)
                      .withMommyModeUnlocked(false)
                      .withDevMommyModeEnabled(false)
                      .withDevMommyModeTier(MommyModeTier.basic)
                      .withDevStackedHomeTilesEnabled(false)
                      .copyWith(
                        developerModeUnlocked: false,
                        uwuModeEnabled: false,
                      );
                  UserProfilePrefs.syncActiveGlobals(next);
                  scope?.settings.updatePrefs(next);
                  onPrefsChanged(next);
                  unawaited(TokenStorageService.saveMommyModeUnlocked(false));
                  Navigator.of(context).pop();
                  TintaToast.info(
                    context,
                    uwu('Fejlesztői beállítások elrejtve.'),
                  );
                },
                icon: const Icon(Icons.visibility_off_outlined, size: 18),
                label: Text(
                  uwu('Fejlesztői beállítások elrejtése'),
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: scheme.error,
                  ),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.visibility_off_outlined,
                    size: 18,
                    color: scheme.error,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    uwu('Fejlesztői beállítások elrejtése'),
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: scheme.error,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (scope == null) {
      return buildBody(prefs);
    }
    return AnimatedBuilder(
      animation: scope.settings,
      builder: (context, _) => buildBody(scope.settings.prefs),
    );
  }
}

void _applyDevPrefs(
  BuildContext context, {
  required UserProfilePrefs nextPrefs,
  ValueChanged<UserProfilePrefs>? onPrefsChanged,
  ValueChanged<UserProfilePrefs>? setLocalState,
}) {
  UserProfilePrefs.syncActiveGlobals(nextPrefs);
  setLocalState?.call(nextPrefs);
  final scope = context.getInheritedWidgetOfExactType<AppProvidersScope>();
  if (scope != null) {
    unawaited(scope.settings.updatePrefs(nextPrefs));
  } else {
    TokenStorageService.saveProfilePrefsToSharedPrefs(nextPrefs);
  }
  onPrefsChanged?.call(nextPrefs);
}

/// Opens the 6-digit numeric SHA-256 PIN verification dialog for
/// unlocking Developer Options' hidden "Speciális mód".
Future<bool> showSpecialModePinDialog(
  BuildContext context, {
  required UserProfilePrefs prefs,
  String? expectedHashOverride,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (dlgCtx) => _SpecialModePinDialog(
      prefs: prefs,
      expectedHashOverride: expectedHashOverride,
    ),
  );
  return result == true;
}

class _SpecialModePinDialog extends StatefulWidget {
  final UserProfilePrefs prefs;
  final String? expectedHashOverride;

  const _SpecialModePinDialog({
    required this.prefs,
    this.expectedHashOverride,
  });

  @override
  State<_SpecialModePinDialog> createState() => _SpecialModePinDialogState();
}

class _SpecialModePinDialogState extends State<_SpecialModePinDialog> {
  final TextEditingController _pinController = TextEditingController();
  String? _errorText;

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  void _attemptUnlock() {
    if (MommyHelper.verifyUnlockPin(
      _pinController.text,
      expectedHashOverride: widget.expectedHashOverride,
    )) {
      HapticFeedback.mediumImpact();
      Navigator.of(context).pop(true);
    } else {
      HapticFeedback.heavyImpact();
      _pinController.clear();
      setState(() => _errorText = 'Hibás PIN-kód');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final inputField = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Add meg a 6 számjegyű PIN-kódot a rejtett opciók feloldásához.',
          style: TextStyle(fontSize: 13),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey<String>('dev-special-mode-pin-input'),
          controller: _pinController,
          scrollPadding: const EdgeInsets.only(bottom: 96.0),
          obscureText: true,
          autofocus: true,
          keyboardType: TextInputType.number,
          maxLength: 6,
          inputFormatters: <TextInputFormatter>[
            FilteringTextInputFormatter.digitsOnly,
          ],
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            letterSpacing: 6,
          ),
          decoration: InputDecoration(
            hintText: '••••••',
            counterText: '',
            errorText: _errorText,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          onChanged: (_) {
            if (_errorText != null) {
              setState(() => _errorText = null);
            }
          },
          onSubmitted: (_) => _attemptUnlock(),
        ),
      ],
    );

    if (TintaLiquidGlassManager.isRealGlassActive(widget.prefs)) {
      return KeyedSubtree(
        key: const ValueKey<String>('dev-special-mode-pin-dialog'),
        child: RealGlassDialog(
          prefs: widget.prefs,
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.lock_outline_rounded,
                color: scheme.primary,
                size: 22,
              ),
              const SizedBox(width: 8),
              const Flexible(
                child: Text(
                  'Speciális mód feloldása',
                  style: TextStyle(fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          content: inputField,
          actions: [
            RealGlassActionButton(
              buttonKey: const ValueKey<String>('dev-special-mode-pin-cancel'),
              prefs: widget.prefs,
              borderRadius: 999,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              onTap: () => Navigator.of(context).pop(false),
              fallback: const SizedBox.shrink(),
              child: Text(
                'Mégse',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                ),
              ),
            ),
            RealGlassActionButton(
              buttonKey: const ValueKey<String>('dev-special-mode-pin-submit'),
              prefs: widget.prefs,
              borderRadius: 999,
              tintColor: scheme.primary,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              onTap: _attemptUnlock,
              fallback: const SizedBox.shrink(),
              child: Text(
                'Feloldás',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: scheme.primary,
                ),
              ),
            ),
          ],
          fallback: const SizedBox.shrink(),
        ),
      );
    }

    return AlertDialog(
      key: const ValueKey<String>('dev-special-mode-pin-dialog'),
      icon: Icon(
        Icons.lock_outline_rounded,
        color: scheme.primary,
        size: 28,
      ),
      title: const Text(
        'Speciális mód feloldása',
        style: TextStyle(fontWeight: FontWeight.w900),
      ),
      content: inputField,
      actions: [
        TextButton(
          key: const ValueKey<String>('dev-special-mode-pin-cancel'),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Mégse'),
        ),
        FilledButton(
          key: const ValueKey<String>('dev-special-mode-pin-submit'),
          onPressed: _attemptUnlock,
          child: const Text('Feloldás'),
        ),
      ],
    );
  }
}

// =============================================================================
// 1. Megjelenés és UI
// =============================================================================
class DeveloperAppearanceSubPage extends StatefulWidget {
  final UserProfilePrefs initialPrefs;
  final ValueChanged<UserProfilePrefs> onPrefsChanged;
  final Future<Uint8List?> Function()? customImagePicker;
  final Future<Directory> Function()? backdropDirectoryProvider;
  final String? mommyPinHashOverride;

  const DeveloperAppearanceSubPage({
    super.key,
    required this.initialPrefs,
    required this.onPrefsChanged,
    this.customImagePicker,
    this.backdropDirectoryProvider,
    this.mommyPinHashOverride,
  });

  @override
  State<DeveloperAppearanceSubPage> createState() =>
      _DeveloperAppearanceSubPageState();
}

class _DeveloperAppearanceSubPageState
    extends State<DeveloperAppearanceSubPage> {
  late UserProfilePrefs _localPrefs;
  late final TextEditingController _cssSkinController;
  bool _isPickingBackdrop = false;

  @override
  void initState() {
    super.initState();
    _localPrefs = widget.initialPrefs;
    _cssSkinController = TextEditingController(
      text: widget.initialPrefs.customSkinCss,
    );
  }

  @override
  void didUpdateWidget(covariant DeveloperAppearanceSubPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialPrefs != widget.initialPrefs) {
      _localPrefs = widget.initialPrefs;
    }
  }

  @override
  void dispose() {
    _cssSkinController.dispose();
    super.dispose();
  }

  UserProfilePrefs _activePrefs(BuildContext context) =>
      AppProvidersScope.maybeOf(context)?.settings.prefs ?? _localPrefs;

  void _update(UserProfilePrefs next) {
    _applyDevPrefs(
      context,
      nextPrefs: next,
      onPrefsChanged: widget.onPrefsChanged,
      setLocalState: (val) => setState(() => _localPrefs = val),
    );
  }

  Future<void> _pickCustomBackdropImage(UserProfilePrefs activePrefs) async {
    if (_isPickingBackdrop) return;
    setState(() => _isPickingBackdrop = true);
    try {
      final Uint8List? bytes;
      if (widget.customImagePicker != null) {
        bytes = await widget.customImagePicker!();
      } else {
        final picked = await ImagePicker().pickImage(
          source: ImageSource.gallery,
        );
        bytes = picked != null ? await picked.readAsBytes() : null;
      }
      if (bytes == null || bytes.isEmpty) return;

      final docsDir = await (widget.backdropDirectoryProvider != null
          ? widget.backdropDirectoryProvider!()
          : getApplicationDocumentsDirectory());
      final targetFile = File('${docsDir.path}/custom_backdrop.jpg');
      targetFile.writeAsBytesSync(bytes, flush: true);

      await FileImage(targetFile).evict();
      await ResizeImage(FileImage(targetFile), width: 1440).evict();

      final lum = await AdaptiveContrastTokens.computeImageLuminance(bytes);
      if (!mounted) return;
      _update(
        activePrefs.copyWith(
          animatedBackdropPreset: AnimatedBackdropPreset.off,
          customBackdropPath: targetFile.path,
          customBackdropLuminance: lum,
        ),
      );
    } catch (_) {
    } finally {
      if (mounted) {
        setState(() => _isPickingBackdrop = false);
      }
    }
  }

  Future<void> _clearCustomBackdropImage(UserProfilePrefs activePrefs) async {
    final existingPath = activePrefs.customBackdropPath;
    _update(activePrefs.copyWith(clearCustomBackdropPath: true));
    if (existingPath != null && existingPath.trim().isNotEmpty) {
      try {
        final f = File(existingPath);
        await FileImage(f).evict();
        await ResizeImage(FileImage(f), width: 1440).evict();
        if (f.existsSync()) {
          f.deleteSync();
        }
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppProvidersScope.maybeOf(context);
    Widget buildPage(UserProfilePrefs activePrefs) {
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;

      return AdaptiveBackgroundScaffold(
        prefs: activePrefs,
        appBar: buildAdaptiveTransparentAppBar(
          context,
          title: uwu('Megjelenés és UI'),
        ),
        body: ListView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          padding: EdgeInsets.fromLTRB(
            16 + MediaQuery.paddingOf(context).left,
            adaptiveAppBarTopPadding(context),
            16 + MediaQuery.paddingOf(context).right,
            36 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            if (!isIOSPlatform) ...[
              const _DevSectionHeader('Háttér és Atmoszféra', icon: Icons.wallpaper_rounded),
              SoftGlassCard(
                prefs: activePrefs,
                padding: const EdgeInsets.all(18),
                borderRadius: OledTheme.largeRadius,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      uwu('Saját háttérkép'),
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w900,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        RealGlassActionButton(
                          prefs: activePrefs,
                          borderRadius: 16,
                          tintColor: scheme.primary,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          onTap: _isPickingBackdrop
                              ? null
                              : () => _pickCustomBackdropImage(activePrefs),
                          fallback: FilledButton.tonalIcon(
                            onPressed: _isPickingBackdrop
                                ? null
                                : () => _pickCustomBackdropImage(activePrefs),
                            icon: _isPickingBackdrop
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.photo_library_rounded,
                                    size: 18),
                            label: Text(uwu('Saját háttérkép kiválasztása')),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_isPickingBackdrop)
                                const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              else
                                Icon(
                                  Icons.photo_library_rounded,
                                  size: 18,
                                  color: scheme.primary,
                                ),
                              const SizedBox(width: 8),
                              Text(
                                uwu('Saját háttérkép kiválasztása'),
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (activePrefs.hasCustomBackdrop)
                          RealGlassActionButton(
                            prefs: activePrefs,
                            borderRadius: 16,
                            tintColor: scheme.error,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            onTap: () => _clearCustomBackdropImage(activePrefs),
                            fallback: OutlinedButton.icon(
                              onPressed: () =>
                                  _clearCustomBackdropImage(activePrefs),
                              icon: const Icon(Icons.delete_outline_rounded,
                                  size: 18),
                              label: Text(uwu('Háttérkép törlése')),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.delete_outline_rounded,
                                  size: 18,
                                  color: scheme.error,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  uwu('Háttérkép törlése'),
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: scheme.onSurface,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            uwu('Háttér sötétítés / kontraszt'),
                            style: theme.textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${(activePrefs.customBackdropDim.clamp(0.0, 0.75) * 100).round()}%',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w900,
                            color: scheme.primary,
                          ),
                        ),
                      ],
                    ),
                    LiquidGlassSlider(
                      prefs: activePrefs,
                      value: activePrefs.customBackdropDim.clamp(0.0, 0.75),
                      min: 0.0,
                      max: 0.75,
                      divisions: 15,
                      onChanged: (v) => _update(
                        activePrefs.copyWith(customBackdropDim: v),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            const _DevSectionHeader('Kísérleti Stílusok és Easter Eggek', icon: Icons.auto_fix_high_rounded),
            Material(
              color: OledTheme.uwuPastelPink.withValues(alpha: 0.14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
                side: BorderSide(
                  color: OledTheme.uwuPastelPink.withValues(alpha: 0.45),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: TintaSwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeThumbColor: OledTheme.uwuPastelPink,
                  title: Text(
                    uwuLabel(
                      'UwU mód',
                      enabled: activePrefs.uwuModeEnabled,
                    ),
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 15,
                    ),
                  ),
                  subtitle: Text(
                    uwuLabel(
                      'Cuki fonetikus átalakítás (r/l -> w, :3, uwu, >w<) és pasztell rózsaszín/levendula árnyalatok az egész appban!',
                      enabled: activePrefs.uwuModeEnabled,
                    ),
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurface.withValues(alpha: 0.75),
                    ),
                  ),
                  value: activePrefs.uwuModeEnabled,
                  onChanged: (val) {
                    HapticFeedback.mediumImpact();
                    var next = activePrefs.copyWith(uwuModeEnabled: val);
                    if (val && next.devMommyModeEnabled) {
                      next = next.withDevMommyModeEnabled(false);
                    }
                    _update(next);
                  },
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (!activePrefs.mommyModeUnlocked)
              Material(
                key: const ValueKey<String>('dev-special-mode-unlock-tile'),
                color: scheme.surfaceContainerHigh.withValues(alpha: 0.55),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22),
                  side: BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: 0.45),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  borderRadius: BorderRadius.circular(22),
                  onTap: () async {
                    HapticFeedback.selectionClick();
                    final unlocked = await showSpecialModePinDialog(
                      context,
                      prefs: activePrefs,
                      expectedHashOverride: widget.mommyPinHashOverride,
                    );
                    if (!unlocked || !mounted) return;
                    _update(activePrefs.withMommyModeUnlocked(true));
                    unawaited(TokenStorageService.saveMommyModeUnlocked(true));
                    if (!context.mounted) return;
                    TintaToast.success(context, 'Speciális mód feloldva');
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    child: Row(
                      children: [
                        DeveloperIconBubble(
                          icon: Icons.lock_outline_rounded,
                          accentColor: scheme.primary,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Speciális mód feloldása',
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '6 számjegyű PIN-kód szükséges a rejtett opciókhoz',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: scheme.onSurface.withValues(alpha: 0.72),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: scheme.onSurface.withValues(alpha: 0.55),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else
              Material(
                color: const Color(0xFFE11D48).withValues(alpha: 0.14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22),
                  side: BorderSide(
                    color: const Color(0xFFE11D48).withValues(alpha: 0.45),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TintaSwitchListTile(
                        key: const ValueKey<String>('dev-mommy-mode-switch'),
                        contentPadding: EdgeInsets.zero,
                        activeThumbColor: const Color(0xFFE11D48),
                        title: const Text(
                          'Mommy mód',
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 15,
                          ),
                        ),
                        subtitle: Text(
                          'Dommy mommy dicséretek, reakciók és üzenetek az egész alkalmazásban',
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurface.withValues(alpha: 0.75),
                          ),
                        ),
                        value: activePrefs.devMommyModeEnabled,
                        onChanged: (val) {
                          HapticFeedback.mediumImpact();
                          _update(activePrefs.withDevMommyModeEnabled(val));
                        },
                      ),
                      if (activePrefs.devMommyModeEnabled) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                key: const ValueKey<String>(
                                  'dev-mommy-tier-basic',
                                ),
                                borderRadius: BorderRadius.circular(14),
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  _update(
                                    activePrefs.withDevMommyModeTier(
                                      MommyModeTier.basic,
                                    ),
                                  );
                                },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: activePrefs.devMommyModeTier ==
                                            MommyModeTier.basic
                                        ? const Color(0xFFE11D48)
                                            .withValues(alpha: 0.28)
                                        : scheme.onSurface
                                            .withValues(alpha: 0.06),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: activePrefs.devMommyModeTier ==
                                              MommyModeTier.basic
                                          ? const Color(0xFFE11D48)
                                          : scheme.onSurface
                                              .withValues(alpha: 0.14),
                                      width: activePrefs.devMommyModeTier ==
                                              MommyModeTier.basic
                                          ? 1.5
                                          : 1.0,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Alap',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 13,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Jelenlegi hangnem',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: scheme.onSurface
                                              .withValues(alpha: 0.72),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: InkWell(
                                key: const ValueKey<String>(
                                  'dev-mommy-tier-explicit',
                                ),
                                borderRadius: BorderRadius.circular(14),
                                onTap: () async {
                                  HapticFeedback.mediumImpact();
                                  if (activePrefs.devMommyModeTier ==
                                      MommyModeTier.explicit) {
                                    return;
                                  }
                                  final confirmed = await showDialog<bool>(
                                    context: context,
                                    barrierDismissible: false,
                                    builder: (dlgCtx) {
                                      if (TintaLiquidGlassManager
                                          .isRealGlassActive(activePrefs)) {
                                        return KeyedSubtree(
                                          key: const ValueKey<String>(
                                            'mommy-explicit-age-dialog',
                                          ),
                                          child: RealGlassDialog(
                                            prefs: activePrefs,
                                            title: const Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.warning_amber_rounded,
                                                  color: Color(0xFFE11D48),
                                                  size: 32,
                                                ),
                                                SizedBox(height: 10),
                                                Text(
                                                  '18+ Korhatáros figyelmeztetés',
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.w900,
                                                  ),
                                                  textAlign: TextAlign.center,
                                                ),
                                              ],
                                            ),
                                            content: const Text(
                                              'Az "Explicit mommy (18+)" mód kifejezetten felnőtt, 18 év feletti felhasználóknak szól. Bátrabb, szigorúan domináns, pikáns és büntető szerepjáték-hangnemet használ az üdvözlésekben, jegyreakciókban, hiányzás-figyelmeztetésekben és értesítésekben.\n\n18 év alatti felhasználók számára ez a mód szigorúan nem ajánlott és korlátozott. Megerősíted, hogy elmúltál 18 éves?',
                                            ),
                                            actions: [
                                              RealGlassActionButton(
                                                buttonKey:
                                                    const ValueKey<String>(
                                                  'mommy-explicit-age-cancel',
                                                ),
                                                prefs: activePrefs,
                                                borderRadius: 999,
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 14,
                                                  vertical: 8,
                                                ),
                                                onTap: () => Navigator.of(dlgCtx)
                                                    .pop(false),
                                                fallback:
                                                    const SizedBox.shrink(),
                                                child: Text(
                                                  'Mégse',
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.w700,
                                                    color: Theme.of(dlgCtx)
                                                        .colorScheme
                                                        .onSurface,
                                                  ),
                                                ),
                                              ),
                                              RealGlassActionButton(
                                                buttonKey:
                                                    const ValueKey<String>(
                                                  'mommy-explicit-age-confirm',
                                                ),
                                                prefs: activePrefs,
                                                borderRadius: 999,
                                                tintColor:
                                                    const Color(0xFFE11D48),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 16,
                                                  vertical: 9,
                                                ),
                                                onTap: () => Navigator.of(dlgCtx)
                                                    .pop(true),
                                                fallback:
                                                    const SizedBox.shrink(),
                                                child: const Text(
                                                  'Elmúltam 18 éves',
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.w800,
                                                    color: Color(0xFFE11D48),
                                                  ),
                                                ),
                                              ),
                                            ],
                                            fallback: const SizedBox.shrink(),
                                          ),
                                        );
                                      }
                                      return AlertDialog(
                                        key: const ValueKey<String>(
                                          'mommy-explicit-age-dialog',
                                        ),
                                        icon: const Icon(
                                          Icons.warning_amber_rounded,
                                          color: Color(0xFFE11D48),
                                          size: 32,
                                        ),
                                        title: const Text(
                                          '18+ Korhatáros figyelmeztetés',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                        content: const Text(
                                          'Az "Explicit mommy (18+)" mód kifejezetten felnőtt, 18 év feletti felhasználóknak szól. Bátrabb, szigorúan domináns, pikáns és büntető szerepjáték-hangnemet használ az üdvözlésekben, jegyreakciókban, hiányzás-figyelmeztetésekben és értesítésekben.\n\n18 év alatti felhasználók számára ez a mód szigorúan nem ajánlott és korlátozott. Megerősíted, hogy elmúltál 18 éves?',
                                        ),
                                        actions: [
                                          TextButton(
                                            key: const ValueKey<String>(
                                              'mommy-explicit-age-cancel',
                                            ),
                                            onPressed: () =>
                                                Navigator.of(dlgCtx).pop(false),
                                            child: const Text('Mégse'),
                                          ),
                                          FilledButton(
                                            key: const ValueKey<String>(
                                              'mommy-explicit-age-confirm',
                                            ),
                                            style: FilledButton.styleFrom(
                                              backgroundColor:
                                                  const Color(0xFFE11D48),
                                              foregroundColor: Colors.white,
                                            ),
                                            onPressed: () =>
                                                Navigator.of(dlgCtx).pop(true),
                                            child: const Text(
                                              'Elmúltam 18 éves',
                                            ),
                                          ),
                                        ],
                                      );
                                    },
                                  );
                                  if (confirmed == true && mounted) {
                                    _update(
                                      activePrefs.withDevMommyModeTier(
                                        MommyModeTier.explicit,
                                        ageConfirmed: true,
                                      ),
                                    );
                                  }
                                },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: activePrefs.devMommyModeTier ==
                                            MommyModeTier.explicit
                                        ? const Color(0xFFBE123C)
                                            .withValues(alpha: 0.34)
                                        : scheme.onSurface
                                            .withValues(alpha: 0.06),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: activePrefs.devMommyModeTier ==
                                              MommyModeTier.explicit
                                          ? const Color(0xFFFB7185)
                                          : scheme.onSurface
                                              .withValues(alpha: 0.14),
                                      width: activePrefs.devMommyModeTier ==
                                              MommyModeTier.explicit
                                          ? 1.5
                                          : 1.0,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Explicit mommy (18+)',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12.5,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Szigorú, domináns 18+',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: scheme.onSurface
                                              .withValues(alpha: 0.72),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 10),
                      RealGlassActionButton(
                        buttonKey: const ValueKey<String>('dev-mommy-lock-btn'),
                        prefs: activePrefs,
                        expandWidth: true,
                        borderRadius: 14,
                        tintColor: const Color(0xFFE11D48),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 9,
                        ),
                        onTap: () {
                          HapticFeedback.lightImpact();
                          _update(activePrefs.withMommyModeUnlocked(false));
                          unawaited(
                            TokenStorageService.saveMommyModeUnlocked(false),
                          );
                          TintaToast.info(context, 'Speciális mód zárolva');
                        },
                        fallback: OutlinedButton.icon(
                          key: const ValueKey<String>('dev-mommy-lock-btn'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFE11D48),
                            side: BorderSide(
                              color: const Color(0xFFE11D48)
                                  .withValues(alpha: 0.45),
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: () {
                            HapticFeedback.lightImpact();
                            _update(activePrefs.withMommyModeUnlocked(false));
                            unawaited(
                              TokenStorageService.saveMommyModeUnlocked(false),
                            );
                            TintaToast.info(context, 'Speciális mód zárolva');
                          },
                          icon: const Icon(Icons.lock_rounded, size: 17),
                          label: const Text(
                            'Zárolás',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.lock_rounded,
                              size: 17,
                              color: Color(0xFFE11D48),
                            ),
                            SizedBox(width: 8),
                            Text(
                              'Zárolás',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: Color(0xFFE11D48),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (!isIOSPlatform) ...[
              const SizedBox(height: 10),
              Material(
                color: const Color(0xFFFFB74D).withValues(alpha: 0.14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22),
                  side: BorderSide(
                    color: const Color(0xFFFFB74D).withValues(alpha: 0.45),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  child: TintaSwitchListTile(
                    key: const ValueKey<String>('dev-fityma-mode-switch'),
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: const Color(0xFFFFB74D),
                    title: Text(
                      uwuLabel(
                        'Fityma Napló mód',
                        enabled: activePrefs.uwuModeEnabled,
                      ),
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 15,
                      ),
                    ),
                    subtitle: Text(
                      uwuLabel(
                        'Lecseréli az alkalmazás nevét és logóját a játékos „Fityma Napló” kiadásra.',
                        enabled: activePrefs.uwuModeEnabled,
                      ),
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurface.withValues(alpha: 0.75),
                      ),
                    ),
                    value: activePrefs.fitymaModeEnabled,
                    onChanged: (val) {
                      HapticFeedback.mediumImpact();
                      final next = activePrefs.withFitymaMode(val);
                      _update(next);
                      unawaited(DynamicIconService.syncIconWithPrefs(next));
                      TintaToast.info(
                        context,
                        val
                            ? 'Fityma Napló mód aktiválva (indítóikon frissítve)'
                            : 'Tinta Napló alapállapot visszaállítva',
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const _DevSectionHeader('Haladó CSS Skin Szerkesztő', icon: Icons.code_rounded),
              SoftGlassCard(
                prefs: activePrefs,
                padding: const EdgeInsets.all(18),
                borderRadius: OledTheme.largeRadius,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TintaSwitchListTile(
                      key: const ValueKey<String>('dev-custom-skin-switch'),
                      contentPadding: EdgeInsets.zero,
                      activeThumbColor: scheme.primary,
                      title: Text(
                        uwuLabel(
                          'Egyéni CSS Skin',
                          enabled: activePrefs.uwuModeEnabled,
                        ),
                        style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 15,
                        ),
                      ),
                      subtitle: Text(
                        uwuLabel(
                          'Élő CSS-változó alapú felület- és témaszerkesztő (:root { --bg, --surface, --accent, --card-radius... }).',
                          enabled: activePrefs.uwuModeEnabled,
                        ),
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurface.withValues(alpha: 0.72),
                        ),
                      ),
                      value: activePrefs.customSkinEnabled,
                      onChanged: (val) {
                        HapticFeedback.selectionClick();
                        _update(
                          activePrefs.withCustomSkin(
                            enabled: val,
                            css: _cssSkinController.text,
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      key: const ValueKey<String>('dev-custom-skin-editor'),
                      controller: _cssSkinController,
                      scrollPadding: const EdgeInsets.only(bottom: 96.0),
                      autocorrect: false,
                      enableSuggestions: false,
                      minLines: 7,
                      maxLines: 12,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        height: 1.38,
                      ),
                      decoration: InputDecoration(
                        hintText: CustomSkinConfig.defaultTemplateCss,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        contentPadding: const EdgeInsets.all(12),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        RealGlassActionButton(
                          buttonKey:
                              const ValueKey<String>('dev-custom-skin-apply'),
                          prefs: activePrefs,
                          borderRadius: 16,
                          tintColor: scheme.primary,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          onTap: () {
                            HapticFeedback.lightImpact();
                            _update(
                              activePrefs.withCustomSkin(
                                enabled: true,
                                css: _cssSkinController.text,
                              ),
                            );
                            TintaToast.success(
                              context,
                              'Egyéni CSS Skin alkalmazva',
                            );
                          },
                          fallback: FilledButton.icon(
                            key:
                                const ValueKey<String>('dev-custom-skin-apply'),
                            onPressed: () {
                              HapticFeedback.lightImpact();
                              _update(
                                activePrefs.withCustomSkin(
                                  enabled: true,
                                  css: _cssSkinController.text,
                                ),
                              );
                              TintaToast.success(
                                context,
                                'Egyéni CSS Skin alkalmazva',
                              );
                            },
                            icon: const Icon(Icons.check_rounded, size: 17),
                            label: Text(
                              uwuLabel(
                                'Alkalmaz',
                                enabled: activePrefs.uwuModeEnabled,
                              ),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.check_rounded,
                                  size: 17, color: scheme.primary),
                              const SizedBox(width: 6),
                              Text(
                                uwuLabel(
                                  'Alkalmaz',
                                  enabled: activePrefs.uwuModeEnabled,
                                ),
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                        ),
                        RealGlassActionButton(
                          buttonKey:
                              const ValueKey<String>('dev-custom-skin-reset'),
                          prefs: activePrefs,
                          borderRadius: 16,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          onTap: () {
                            HapticFeedback.lightImpact();
                            _cssSkinController.text =
                                CustomSkinConfig.defaultTemplateCss;
                            _update(
                              activePrefs.withCustomSkin(
                                enabled: false,
                                css: CustomSkinConfig.defaultTemplateCss,
                              ),
                            );
                            TintaToast.info(
                              context,
                              'Egyéni CSS Skin alaphelyzetbe állítva',
                            );
                          },
                          fallback: OutlinedButton.icon(
                            key:
                                const ValueKey<String>('dev-custom-skin-reset'),
                            onPressed: () {
                              HapticFeedback.lightImpact();
                              _cssSkinController.text =
                                  CustomSkinConfig.defaultTemplateCss;
                              _update(
                                activePrefs.withCustomSkin(
                                  enabled: false,
                                  css: CustomSkinConfig.defaultTemplateCss,
                                ),
                              );
                              TintaToast.info(
                                context,
                                'Egyéni CSS Skin alaphelyzetbe állítva',
                              );
                            },
                            icon:
                                const Icon(Icons.restart_alt_rounded, size: 17),
                            label: Text(
                              uwuLabel(
                                'Alaphelyzet',
                                enabled: activePrefs.uwuModeEnabled,
                              ),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.restart_alt_rounded,
                                  size: 17, color: scheme.primary),
                              const SizedBox(width: 6),
                              Text(
                                uwuLabel(
                                  'Alaphelyzet',
                                  enabled: activePrefs.uwuModeEnabled,
                                ),
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                        ),
                        RealGlassActionButton(
                          prefs: activePrefs,
                          borderRadius: 16,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          onTap: () async {
                            try {
                              await Clipboard.setData(
                                ClipboardData(text: _cssSkinController.text),
                              );
                              if (!context.mounted) return;
                              TintaToast.info(context, 'CSS vágólapra másolva');
                            } catch (_) {}
                          },
                          fallback: TextButton.icon(
                            onPressed: () async {
                              try {
                                await Clipboard.setData(
                                  ClipboardData(text: _cssSkinController.text),
                                );
                                if (!context.mounted) return;
                                TintaToast.info(
                                    context, 'CSS vágólapra másolva');
                              } catch (_) {}
                            },
                            icon: const Icon(Icons.copy_rounded, size: 16),
                            label: Text(
                              uwuLabel(
                                'Másolás',
                                enabled: activePrefs.uwuModeEnabled,
                              ),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.copy_rounded,
                                  size: 16, color: scheme.primary),
                              const SizedBox(width: 6),
                              Text(
                                uwuLabel(
                                  'Másolás',
                                  enabled: activePrefs.uwuModeEnabled,
                                ),
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                        ),
                        RealGlassActionButton(
                          prefs: activePrefs,
                          borderRadius: 16,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          onTap: () async {
                            try {
                              final clip =
                                  await Clipboard.getData('text/plain');
                              if (!mounted || !context.mounted) return;
                              final pasted = clip?.text;
                              if (pasted == null || pasted.trim().isEmpty) {
                                return;
                              }
                              _cssSkinController.text = pasted;
                              TintaToast.info(context, 'CSS beillesztve');
                            } catch (_) {}
                          },
                          fallback: TextButton.icon(
                            onPressed: () async {
                              try {
                                final clip =
                                    await Clipboard.getData('text/plain');
                                if (!mounted || !context.mounted) return;
                                final pasted = clip?.text;
                                if (pasted == null || pasted.trim().isEmpty) {
                                  return;
                                }
                                _cssSkinController.text = pasted;
                                TintaToast.info(context, 'CSS beillesztve');
                              } catch (_) {}
                            },
                            icon: const Icon(Icons.paste_rounded, size: 16),
                            label: Text(
                              uwuLabel(
                                'Beillesztés',
                                enabled: activePrefs.uwuModeEnabled,
                              ),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.paste_rounded,
                                  size: 16, color: scheme.primary),
                              const SizedBox(width: 6),
                              Text(
                                uwuLabel(
                                  'Beillesztés',
                                  enabled: activePrefs.uwuModeEnabled,
                                ),
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      );
    }

    if (scope == null) {
      return buildPage(_localPrefs);
    }
    return AnimatedBuilder(
      animation: scope.settings,
      builder: (context, _) => buildPage(_activePrefs(context)),
    );
  }
}

// =============================================================================
// 2. Demó mód és Tesztadatok
// =============================================================================
class DeveloperDemoModeSubPage extends StatefulWidget {
  final UserProfilePrefs initialPrefs;
  final ValueChanged<UserProfilePrefs> onPrefsChanged;

  const DeveloperDemoModeSubPage({
    super.key,
    required this.initialPrefs,
    required this.onPrefsChanged,
  });

  @override
  State<DeveloperDemoModeSubPage> createState() =>
      _DeveloperDemoModeSubPageState();
}

class _DeveloperDemoModeSubPageState extends State<DeveloperDemoModeSubPage> {
  late UserProfilePrefs _localPrefs;

  @override
  void initState() {
    super.initState();
    _localPrefs = widget.initialPrefs;
  }

  void _toggleDemo(BuildContext context, UserProfilePrefs current, bool val) {
    HapticFeedback.mediumImpact();
    final next = current.withDemoMode(val);
    _applyDevPrefs(
      context,
      nextPrefs: next,
      onPrefsChanged: widget.onPrefsChanged,
      setLocalState: (p) => setState(() => _localPrefs = p),
    );
    TintaToast.success(
      context,
      val
          ? 'Demó mód aktiválva (Kovács Bence • 11.B)'
          : 'Valós KRÉTA munkamenet visszaállítva',
    );
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppProvidersScope.maybeOf(context);

    Widget buildPage(UserProfilePrefs activePrefs) {
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;
      final isDemo = activePrefs.demoModeEnabled;
      const demoAccent = Color(0xFF22C55E);

      return AdaptiveBackgroundScaffold(
        prefs: activePrefs,
        appBar: buildAdaptiveTransparentAppBar(
          context,
          title: uwu('Demó mód és Tesztadatok'),
        ),
        body: ListView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          padding: EdgeInsets.fromLTRB(
            16 + MediaQuery.paddingOf(context).left,
            adaptiveAppBarTopPadding(context),
            16 + MediaQuery.paddingOf(context).right,
            36 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            const _DevSectionHeader('Demó Adatkészlet Vezérlés', icon: Icons.toggle_on_outlined),
            SoftGlassCard(
              prefs: activePrefs,
              padding: const EdgeInsets.all(18),
              borderRadius: OledTheme.largeRadius,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TintaSwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: demoAccent,
                    title: Text(
                      uwuLabel(
                        'Demó mód',
                        enabled: activePrefs.uwuModeEnabled,
                      ),
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 15,
                      ),
                    ),
                    subtitle: Text(
                      uwuLabel(
                        'Teljes bemutató adatkészlet (Kovács Bence • 11.B) a tinta-naplo.mlnlbrt.hu képernyőképekhez. A főoldalon nem jelenít meg zavaró szalagcímet.',
                        enabled: activePrefs.uwuModeEnabled,
                      ),
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurface.withValues(alpha: 0.74),
                      ),
                    ),
                    value: isDemo,
                    onChanged: (val) => _toggleDemo(context, activePrefs, val),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: demoAccent.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: demoAccent.withValues(alpha: 0.30),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.shield_outlined,
                          size: 18,
                          color: demoAccent,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            uwuLabel(
                              'Teljes izoláció: a valós KRÉTA munkameneted, SecureStorage tokenjeid és letöltött adataid érintetlenek maradnak, kikapcsoláskor azonnal visszatöltenek.',
                              enabled: activePrefs.uwuModeEnabled,
                            ),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.onSurface.withValues(alpha: 0.82),
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const _DevSectionHeader('Aktív Demó Adatkészlet', icon: Icons.dataset_rounded),
            SoftGlassCard(
              prefs: activePrefs,
              padding: const EdgeInsets.all(18),
              borderRadius: OledTheme.largeRadius,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    uwu('Aktív demó adatkészlet'),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const _DevInfoRow('Tanuló', DemoDataService.demoStudentName),
                  const _DevInfoRow(
                    'Intézmény',
                    '${DemoDataService.demoSchoolName} (${DemoDataService.demoClassName})',
                  ),
                  const _DevInfoRow(
                    'Órarend',
                    'Dinamikus H-P órarend (aktív óra, helyettesítés, elmaradó óra)',
                  ),
                  const _DevInfoRow(
                    'Értékelések',
                    '28 jegy / 8 tantárgy • 4.58 súlyozott átlag',
                  ),
                  const _DevInfoRow(
                    'Egyéb modulok',
                    '4 számonkérés • 4 házi • 2 igazolt mulasztás • 3 üzenet',
                  ),
                  const SizedBox(height: 14),
                  RealGlassActionButton(
                    prefs: activePrefs,
                    expandWidth: true,
                    borderRadius: 16,
                    tintColor: scheme.primary,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    onTap: () {
                      HapticFeedback.lightImpact();
                      DemoDataService.instance.regenerateNow();
                      TintaToast.success(
                        context,
                        'Demó órarend és időzítések frissítve a jelenlegi időhöz',
                      );
                    },
                    fallback: FilledButton.tonalIcon(
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        DemoDataService.instance.regenerateNow();
                        TintaToast.success(
                          context,
                          'Demó órarend és időzítések frissítve a jelenlegi időhöz',
                        );
                      },
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Demó időzítések újragenerálása (Most)'),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.refresh_rounded,
                            size: 18, color: scheme.primary),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'Demó időzítések újragenerálása (Most)',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (isDemo) ...[
                    const SizedBox(height: 8),
                    RealGlassActionButton(
                      prefs: activePrefs,
                      expandWidth: true,
                      borderRadius: 16,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      onTap: () => _toggleDemo(context, activePrefs, false),
                      fallback: OutlinedButton.icon(
                        onPressed: () => _toggleDemo(context, activePrefs, false),
                        icon: const Icon(Icons.restore_rounded, size: 18),
                        label: const Text('Valós munkamenetre visszaállás'),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.restore_rounded,
                              size: 18, color: scheme.primary),
                          const SizedBox(width: 8),
                          Text(
                            'Valós munkamenetre visszaállás',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (scope == null) {
      return buildPage(_localPrefs);
    }
    return AnimatedBuilder(
      animation: scope.settings,
      builder: (context, _) => buildPage(scope.settings.prefs),
    );
  }
}

// =============================================================================
// 3. KRÉTA Auth és Hálózat
// =============================================================================
class DeveloperAuthNetworkSubPage extends StatefulWidget {
  final UserProfilePrefs initialPrefs;
  final TokenStorageService? tokenStorage;
  final KretaClient? kretaClient;

  const DeveloperAuthNetworkSubPage({
    super.key,
    required this.initialPrefs,
    this.tokenStorage,
    this.kretaClient,
  });

  @override
  State<DeveloperAuthNetworkSubPage> createState() =>
      _DeveloperAuthNetworkSubPageState();
}

class _DeveloperAuthNetworkSubPageState
    extends State<DeveloperAuthNetworkSubPage> {
  StoredSession? _storedSession;
  LogoutDiagnosticEntry? _lastLogoutReason;
  List<AuthEventEntry> _authTimeline = const [];
  bool _loadingSession = true;
  bool _testingRefresh = false;
  bool _testingSync = false;
  String? _diagResult;

  TokenStorageService get _storage =>
      widget.tokenStorage ?? const TokenStorageService();

  @override
  void initState() {
    super.initState();
    _loadSessionState();
  }

  Future<void> _loadSessionState() async {
    StoredSession? loaded;
    LogoutDiagnosticEntry? logoutReason;
    List<AuthEventEntry> timeline = const [];
    try {
      loaded = await _storage.loadSession();
    } catch (_) {
      loaded = null;
    }
    try {
      logoutReason = await TokenStorageService.loadLastLogoutReason();
    } catch (_) {
      logoutReason = null;
    }
    try {
      timeline = await TokenStorageService.loadAuthEventTimeline();
    } catch (_) {
      timeline = const [];
    }
    if (!mounted) return;
    setState(() {
      _storedSession = loaded;
      _lastLogoutReason = logoutReason;
      _authTimeline = timeline;
      _loadingSession = false;
    });
  }

  Future<void> _testTokenRefresh() async {
    if (_testingRefresh) return;
    setState(() {
      _testingRefresh = true;
      _diagResult = null;
    });
    KretaClient? tempClient;
    try {
      final session = await _storage.loadSession();
      if (session == null) {
        if (!mounted) return;
        setState(() => _diagResult = 'Nincs mentett KRÉTA munkamenet.');
        TintaToast.info(context, 'Nincs mentett munkamenet a teszthez');
        return;
      }
      final client = widget.kretaClient ??
          (tempClient = KretaClient(storage: _storage));
      final refreshed = await _storage.refreshToken(
        session: session,
        httpClient: null,
        clientId: client.clientId,
      );
      final updatedTimeline = await TokenStorageService.loadAuthEventTimeline();
      if (!mounted) return;
      final fmt = DateFormat('yyyy. MM. dd. HH:mm:ss');
      setState(() {
        _storedSession = refreshed;
        _authTimeline = updatedTimeline;
        _diagResult =
            'Token frissítés sikeres • Új lejárat: ${fmt.format(refreshed.expiresAt.toLocal())}';
      });
      TintaToast.success(context, 'KRÉTA token sikeresen frissítve');
    } catch (e) {
      final updatedTimeline = await TokenStorageService.loadAuthEventTimeline();
      if (!mounted) return;
      setState(() {
        _authTimeline = updatedTimeline;
        _diagResult = 'Token frissítés hiba: $e';
      });
      TintaToast.error(context, 'Token frissítés sikertelen');
    } finally {
      tempClient?.close();
      if (mounted) {
        setState(() => _testingRefresh = false);
      }
    }
  }

  Future<void> _testApiSync(UserProfilePrefs activePrefs) async {
    if (_testingSync) return;
    setState(() {
      _testingSync = true;
      _diagResult = null;
    });
    final sw = Stopwatch()..start();
    KretaClient? tempClient;
    try {
      if (activePrefs.demoModeEnabled) {
        final data = DemoDataService.instance.buildDashboardData();
        sw.stop();
        if (!mounted) return;
        setState(() {
          _diagResult =
              'Demó mód aktív (${sw.elapsedMilliseconds} ms) - valós API hívás letiltva (${data.allGrades.length} jegy, ${data.todaysLessons.length} mai óra).';
        });
        return;
      }
      final session = _storedSession ?? await _storage.loadSession();
      if (session == null) {
        if (!mounted) return;
        setState(() => _diagResult = 'Nincs aktív munkamenet.');
        return;
      }
      final client = widget.kretaClient ??
          (tempClient = KretaClient(storage: _storage));
      final profile = await client.fetchStudentProfile(session);
      sw.stop();
      if (!mounted) return;
      setState(() {
        _diagResult =
            'API válasz OK (${sw.elapsedMilliseconds} ms) • Intézmény: ${profile?.instituteName ?? session.instituteCode}';
      });
      TintaToast.success(
        context,
        'API szinkron OK (${sw.elapsedMilliseconds} ms)',
      );
    } catch (e) {
      sw.stop();
      if (!mounted) return;
      setState(() {
        _diagResult = 'API hiba (${sw.elapsedMilliseconds} ms): $e';
      });
      TintaToast.error(context, 'API diagnosztika hibával zárult');
    } finally {
      tempClient?.close();
      if (mounted) {
        setState(() => _testingSync = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final activePrefs =
        AppProvidersScope.maybeOf(context)?.settings.prefs ?? widget.initialPrefs;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fmt = DateFormat('yyyy. MM. dd. HH:mm:ss');
    final s = _storedSession;

    final String tokenStatusLabel;
    if (_loadingSession) {
      tokenStatusLabel = 'Betöltés...';
    } else if (s == null) {
      tokenStatusLabel = 'Nincs mentett munkamenet';
    } else if (s.isExpired) {
      tokenStatusLabel = 'Lejárt / előfrissítésre vár';
    } else {
      tokenStatusLabel = 'Érvényes';
    }

    return AdaptiveBackgroundScaffold(
      prefs: activePrefs,
      appBar: buildAdaptiveTransparentAppBar(
        context,
        title: uwu('KRÉTA Auth és Hálózat'),
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: EdgeInsets.fromLTRB(
          16 + MediaQuery.paddingOf(context).left,
          adaptiveAppBarTopPadding(context),
          16 + MediaQuery.paddingOf(context).right,
          36 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          const _DevSectionHeader('Hitelesítés és API Kapcsolat', icon: Icons.vpn_key_outlined),
          SoftGlassCard(
            prefs: activePrefs,
            padding: const EdgeInsets.all(16),
            borderRadius: OledTheme.largeRadius,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  uwu('OAuth2 Munkamenet és Token állapot'),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 12),
                _DevInfoRow(
                  'Aktív mód',
                  activePrefs.demoModeEnabled
                      ? 'Demó mód (szigetelt)'
                      : 'Valós KRÉTA kliens',
                ),
                _DevInfoRow('Token állapot', tokenStatusLabel),
                _DevInfoRow('Intézménykód', s?.instituteCode ?? '-'),
                _DevInfoRow('Felhasználó', s?.userName ?? '-'),
                _DevInfoRow(
                  'Lejárat ideje',
                  s != null ? fmt.format(s.expiresAt.toLocal()) : '-',
                ),
                const _DevInfoRow('IdP végpont', KretaAuthConfig.tokenEndpoint),
                const _DevInfoRow('Kliens azonosító', KretaAuthConfig.clientIdIos),
                const SizedBox(height: 14),
                RealGlassActionButton(
                  prefs: activePrefs,
                  expandWidth: true,
                  borderRadius: 16,
                  tintColor: scheme.primary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  onTap: _testingRefresh ? null : _testTokenRefresh,
                  fallback: FilledButton.tonalIcon(
                    onPressed: _testingRefresh ? null : _testTokenRefresh,
                    icon: _testingRefresh
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.key_rounded, size: 18),
                    label: Text(
                      uwuLabel(
                        'Token frissítés tesztelése',
                        enabled: activePrefs.uwuModeEnabled,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_testingRefresh)
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      else
                        Icon(Icons.key_rounded,
                            size: 18, color: scheme.primary),
                      const SizedBox(width: 8),
                      Text(
                        uwuLabel(
                          'Token frissítés tesztelése',
                          enabled: activePrefs.uwuModeEnabled,
                        ),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                RealGlassActionButton(
                  prefs: activePrefs,
                  expandWidth: true,
                  borderRadius: 16,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  onTap: _testingSync ? null : () => _testApiSync(activePrefs),
                  fallback: OutlinedButton.icon(
                    onPressed:
                        _testingSync ? null : () => _testApiSync(activePrefs),
                    icon: _testingSync
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.network_check_rounded, size: 18),
                    label: Text(
                      uwuLabel(
                        'API szinkron diagnosztika',
                        enabled: activePrefs.uwuModeEnabled,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_testingSync)
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      else
                        Icon(Icons.network_check_rounded,
                            size: 18, color: scheme.primary),
                      const SizedBox(width: 8),
                      Text(
                        uwuLabel(
                          'API szinkron diagnosztika',
                          enabled: activePrefs.uwuModeEnabled,
                        ),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_diagResult != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHigh.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      _diagResult!,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          const _DevSectionHeader('Esemény- és Hibanaplók', icon: Icons.history_rounded),
          SoftGlassCard(
            prefs: activePrefs,
            padding: const EdgeInsets.all(18),
            borderRadius: OledTheme.largeRadius,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  uwu('Utolsó kijelentkezés oka (last_logout_reason)'),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 10),
                if (_lastLogoutReason == null)
                  Text(
                    uwu('Nincs rögzített kijelentkezési esemény.'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurface.withValues(alpha: 0.72),
                    ),
                  )
                else ...[
                  _DevInfoRow(
                    'Időpont',
                    fmt.format(_lastLogoutReason!.timestamp.toLocal()),
                  ),
                  _DevInfoRow('Hívó metódus', _lastLogoutReason!.caller),
                  _DevInfoRow('Ok', _lastLogoutReason!.reason),
                  if (_lastLogoutReason!.httpStatusCode != null)
                    _DevInfoRow(
                      'HTTP státusz',
                      '${_lastLogoutReason!.httpStatusCode}',
                    ),
                  if (_lastLogoutReason!.errorBody != null &&
                      _lastLogoutReason!.errorBody!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHigh
                            .withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        _lastLogoutReason!.errorBody!,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontFamily: 'monospace',
                          color: scheme.onSurface.withValues(alpha: 0.88),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      RealGlassActionButton(
                        prefs: activePrefs,
                        borderRadius: 16,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        onTap: () async {
                          final entry = _lastLogoutReason;
                          if (entry == null) return;
                          await Clipboard.setData(
                            ClipboardData(text: entry.toDiagnosticSummary()),
                          );
                          if (!context.mounted) return;
                          TintaToast.info(
                            context,
                            'Kijelentkezési napló vágólapra másolva',
                          );
                        },
                        fallback: OutlinedButton.icon(
                          onPressed: () async {
                            final entry = _lastLogoutReason;
                            if (entry == null) return;
                            await Clipboard.setData(
                              ClipboardData(text: entry.toDiagnosticSummary()),
                            );
                            if (!context.mounted) return;
                            TintaToast.info(
                              context,
                              'Kijelentkezési napló vágólapra másolva',
                            );
                          },
                          icon: const Icon(Icons.copy_rounded, size: 16),
                          label: Text(
                            uwuLabel(
                              'Másolás',
                              enabled: activePrefs.uwuModeEnabled,
                            ),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.copy_rounded,
                                size: 16, color: scheme.primary),
                            const SizedBox(width: 6),
                            Text(
                              uwuLabel(
                                'Másolás',
                                enabled: activePrefs.uwuModeEnabled,
                              ),
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: scheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                      RealGlassActionButton(
                        prefs: activePrefs,
                        borderRadius: 16,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        onTap: () async {
                          await TokenStorageService.clearLastLogoutReason();
                          if (!mounted) return;
                          setState(() => _lastLogoutReason = null);
                        },
                        fallback: TextButton.icon(
                          onPressed: () async {
                            await TokenStorageService.clearLastLogoutReason();
                            if (!mounted) return;
                            setState(() => _lastLogoutReason = null);
                          },
                          icon:
                              const Icon(Icons.delete_outline_rounded, size: 16),
                          label: Text(
                            uwuLabel(
                              'Napló törlése',
                              enabled: activePrefs.uwuModeEnabled,
                            ),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.delete_outline_rounded,
                                size: 16, color: scheme.error),
                            const SizedBox(width: 6),
                            Text(
                              uwuLabel(
                                'Napló törlése',
                                enabled: activePrefs.uwuModeEnabled,
                              ),
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: scheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          const _DevSectionHeader('Hitelesítési Eseménynapló', icon: Icons.timeline_rounded),
          SoftGlassCard(
            key: const ValueKey<String>('dev-auth-timeline-card'),
            prefs: activePrefs,
            padding: const EdgeInsets.all(18),
            borderRadius: OledTheme.largeRadius,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        uwu('Hitelesítési eseménynapló (utolsó 25)'),
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: uwuLabel(
                        'Frissítés',
                        enabled: activePrefs.uwuModeEnabled,
                      ),
                      onPressed: _loadSessionState,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_authTimeline.isEmpty)
                  Text(
                    uwu('Nincs rögzített hitelesítési esemény.'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurface.withValues(alpha: 0.72),
                    ),
                  )
                else ...[
                  Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(maxHeight: 260),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHigh.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        TokenStorageService.formatAuthEventTimeline(
                          _authTimeline,
                        ),
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontFamily: 'monospace',
                          height: 1.4,
                          color: scheme.onSurface.withValues(alpha: 0.9),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      RealGlassActionButton(
                        buttonKey:
                            const ValueKey<String>('dev-auth-timeline-copy'),
                        prefs: activePrefs,
                        borderRadius: 16,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        onTap: () async {
                          try {
                            final formatted =
                                TokenStorageService.formatAuthEventTimeline(
                              _authTimeline,
                            );
                            await Clipboard.setData(
                              ClipboardData(text: formatted),
                            );
                            if (!context.mounted) return;
                            TintaToast.info(
                              context,
                              'Hitelesítési eseménynapló vágólapra másolva',
                            );
                          } catch (_) {}
                        },
                        fallback: OutlinedButton.icon(
                          key: const ValueKey<String>('dev-auth-timeline-copy'),
                          onPressed: () async {
                            try {
                              final formatted =
                                  TokenStorageService.formatAuthEventTimeline(
                                _authTimeline,
                              );
                              await Clipboard.setData(
                                ClipboardData(text: formatted),
                              );
                              if (!context.mounted) return;
                              TintaToast.info(
                                context,
                                'Hitelesítési eseménynapló vágólapra másolva',
                              );
                            } catch (_) {}
                          },
                          icon: const Icon(Icons.copy_rounded, size: 16),
                          label: Text(
                            uwuLabel(
                              'Másolás',
                              enabled: activePrefs.uwuModeEnabled,
                            ),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.copy_rounded,
                                size: 16, color: scheme.primary),
                            const SizedBox(width: 6),
                            Text(
                              uwuLabel(
                                'Másolás',
                                enabled: activePrefs.uwuModeEnabled,
                              ),
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: scheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                      RealGlassActionButton(
                        prefs: activePrefs,
                        borderRadius: 16,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        onTap: () async {
                          await TokenStorageService.clearAuthEventTimeline();
                          if (!mounted) return;
                          setState(() => _authTimeline = const []);
                        },
                        fallback: TextButton.icon(
                          onPressed: () async {
                            await TokenStorageService.clearAuthEventTimeline();
                            if (!mounted) return;
                            setState(() => _authTimeline = const []);
                          },
                          icon:
                              const Icon(Icons.delete_outline_rounded, size: 16),
                          label: Text(
                            uwuLabel(
                              'Napló törlése',
                              enabled: activePrefs.uwuModeEnabled,
                            ),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.delete_outline_rounded,
                                size: 16, color: scheme.error),
                            const SizedBox(width: 6),
                            Text(
                              uwuLabel(
                                'Napló törlése',
                                enabled: activePrefs.uwuModeEnabled,
                              ),
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: scheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          const _DevSectionHeader(
            'KRÉTA Üzenetek Diagnosztika',
            icon: Icons.mail_outline_rounded,
          ),
          SoftGlassCard(
            key: const ValueKey<String>('dev-messages-diagnostics-card'),
            prefs: activePrefs,
            padding: const EdgeInsets.all(18),
            borderRadius: OledTheme.largeRadius,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        uwu('Postaláda végpont napló (utolsó 30)'),
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: uwuLabel(
                        'Üzenetek próba lekérése',
                        enabled: activePrefs.uwuModeEnabled,
                      ),
                      onPressed: () async {
                        final sess = _storedSession ?? await _storage.loadSession();
                        if (sess == null) return;
                        KretaClient? temp;
                        try {
                          final client = widget.kretaClient ??
                              (temp = KretaClient(storage: _storage));
                          await client.fetchMessages(sess);
                        } finally {
                          temp?.close();
                        }
                        if (mounted) setState(() {});
                      },
                      icon: const Icon(Icons.sync_rounded, size: 18),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(maxHeight: 200),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHigh.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      KretaClient.formatMessageDiagnostics(),
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontFamily: 'monospace',
                        height: 1.4,
                        color: scheme.onSurface.withValues(alpha: 0.9),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// 4. Wear OS és Külső Integrációk
// =============================================================================
class DeveloperIntegrationsSubPage extends StatefulWidget {
  final UserProfilePrefs initialPrefs;
  final ValueChanged<UserProfilePrefs>? onPrefsChanged;
  final TokenStorageService? tokenStorage;
  final WearSyncService? wearSyncService;
  final HomeWidgetSyncService? homeWidgetSyncService;

  const DeveloperIntegrationsSubPage({
    super.key,
    required this.initialPrefs,
    this.onPrefsChanged,
    this.tokenStorage,
    this.wearSyncService,
    this.homeWidgetSyncService,
  });

  @override
  State<DeveloperIntegrationsSubPage> createState() =>
      _DeveloperIntegrationsSubPageState();
}

class _DeveloperIntegrationsSubPageState
    extends State<DeveloperIntegrationsSubPage> {
  late UserProfilePrefs _localPrefs;
  WearConnectionStatus _status = WearConnectionStatus.disconnected;
  bool _loading = true;
  bool _syncing = false;

  WearSyncService get _wear =>
      widget.wearSyncService ?? WearSyncService.instance;
  TokenStorageService get _storage =>
      widget.tokenStorage ?? const TokenStorageService();

  @override
  void initState() {
    super.initState();
    _localPrefs = widget.initialPrefs;
    if (isAndroidPlatform) {
      _refreshWear();
    } else {
      _loading = false;
    }
  }

  UserProfilePrefs _activePrefs(BuildContext context) =>
      AppProvidersScope.maybeOf(context)?.settings.prefs ?? _localPrefs;

  Future<void> _refreshWear() async {
    try {
      final s = await _wear.getConnectionStatus();
      if (!mounted) return;
      setState(() {
        _status = s;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _manualWearSync(UserProfilePrefs activePrefs) async {
    if (!isAndroidPlatform || _syncing) return;
    setState(() => _syncing = true);
    try {
      final realSession = await _storage.loadSession();
      if (realSession == null) {
        if (!mounted) return;
        TintaToast.error(context, 'Nincs mentett valós munkamenet a szinkronhoz');
        return;
      }
      final ok = await _wear.syncSessionToWatch(
        session: realSession,
        nickname: activePrefs.nickname,
        forceSync: true,
      );
      final updated = await _wear.getConnectionStatus();
      if (!mounted) return;
      setState(() => _status = updated);
      TintaToast.show(
        context,
        ok
            ? 'Wear OS munkamenet szinkronizálva'
            : 'Wear OS szinkron sikertelen',
        type: ok ? TintaToastType.success : TintaToastType.error,
      );
    } catch (_) {
      if (mounted) {
        TintaToast.error(context, 'Wear OS szinkron sikertelen');
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppProvidersScope.maybeOf(context);

    Widget buildBody(UserProfilePrefs activePrefs) {
      if (isIOSPlatform) {
        return AdaptiveBackgroundScaffold(
          prefs: activePrefs,
          appBar: buildAdaptiveTransparentAppBar(
            context,
            title: uwu('Integrációk'),
          ),
          body: ListView(
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            padding: EdgeInsets.fromLTRB(
              16,
              adaptiveAppBarTopPadding(context),
              16,
              28 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              SoftGlassCard(
                prefs: activePrefs,
                padding: const EdgeInsets.all(18),
                borderRadius: OledTheme.largeRadius,
                child: Text(
                  uwu(
                    'A Wear OS és MenetrendGO alkalmazásindítás funkciók iOS rendszeren nem érhetők el.',
                  ),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        height: 1.4,
                      ),
                ),
              ),
            ],
          ),
        );
      }
      final theme = Theme.of(context);
      final timeFmt = DateFormat('yyyy. MM. dd. HH:mm');

      return AdaptiveBackgroundScaffold(
        prefs: activePrefs,
        appBar: buildAdaptiveTransparentAppBar(
          context,
          title: uwu('Wear OS és Külső Integrációk'),
        ),
        body: ListView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          padding: EdgeInsets.fromLTRB(
            16,
            adaptiveAppBarTopPadding(context),
            16,
            28 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            const _DevSectionHeader('Viselhető Eszközök (Wear OS)', icon: Icons.watch_outlined),
            SoftGlassCard(
              prefs: activePrefs,
              padding: const EdgeInsets.all(18),
              borderRadius: OledTheme.largeRadius,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    uwu('Wear OS Okosóra Kapcsolat'),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _DevInfoRow(
                    'Állapot',
                    _loading
                        ? 'Lekérdezés...'
                        : (_status.isConnected
                            ? 'Csatlakozva'
                            : 'Nincs csatlakozva'),
                  ),
                  _DevInfoRow(
                    'Eszköz',
                    _status.resolvedDeviceName ?? 'Ismeretlen / nem elérhető',
                  ),
                  _DevInfoRow(
                    'Utolsó szinkron',
                    _status.lastSyncedAt != null
                        ? timeFmt.format(_status.lastSyncedAt!)
                        : '-',
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: RealGlassActionButton(
                          prefs: activePrefs,
                          expandWidth: true,
                          borderRadius: 16,
                          tintColor: Theme.of(context).colorScheme.primary,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                          onTap: _syncing
                              ? null
                              : () => _manualWearSync(activePrefs),
                          fallback: FilledButton.tonalIcon(
                            onPressed: _syncing
                                ? null
                                : () => _manualWearSync(activePrefs),
                            icon: _syncing
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.watch_rounded, size: 18),
                            label: Text(
                              uwuLabel(
                                'Manuális óra szinkron',
                                enabled: activePrefs.uwuModeEnabled,
                              ),
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (_syncing)
                                const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              else
                                Icon(Icons.watch_rounded,
                                    size: 18,
                                    color:
                                        Theme.of(context).colorScheme.primary),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  uwuLabel(
                                    'Manuális óra szinkron',
                                    enabled: activePrefs.uwuModeEnabled,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.outlined(
                        tooltip: uwuLabel(
                          'Állapot frissítése',
                          enabled: activePrefs.uwuModeEnabled,
                        ),
                        onPressed: _refreshWear,
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const _DevSectionHeader('Utazástervező Integráció', icon: Icons.directions_bus_rounded),
            SoftGlassCard(
              prefs: activePrefs,
              padding: const EdgeInsets.all(18),
              borderRadius: OledTheme.largeRadius,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    uwu('MenetrendGO Mélyhivatkozás'),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _DevInfoRow(
                    'Otthoni megálló',
                    activePrefs.primaryHomeStop.isNotEmpty
                        ? activePrefs.primaryHomeStop
                        : 'Nincs megadva',
                  ),
                  _DevInfoRow(
                    'Iskolai megálló',
                    activePrefs.primarySchoolStop.isNotEmpty
                        ? activePrefs.primarySchoolStop
                        : 'Nincs megadva',
                  ),
                  _DevInfoRow(
                    'Séta tempó',
                    '${activePrefs.walkingSpeedKmh.toStringAsFixed(1)} km/h',
                  ),
                  if (isAndroidPlatform) ...[
                    const SizedBox(height: 12),
                    RealGlassActionButton(
                      prefs: activePrefs,
                      expandWidth: true,
                      borderRadius: 16,
                      tintColor: Theme.of(context).colorScheme.primary,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      onTap: () {
                        HapticFeedback.lightImpact();
                        unawaited(
                          MenetrendService.openInMenetrendGo(prefs: activePrefs),
                        );
                      },
                      fallback: FilledButton.tonalIcon(
                        onPressed: () {
                          HapticFeedback.lightImpact();
                          unawaited(
                            MenetrendService.openInMenetrendGo(
                                prefs: activePrefs),
                          );
                        },
                        icon: const Icon(Icons.open_in_new_rounded, size: 18),
                        label: Text(
                          uwuLabel(
                            'MenetrendGO mélyhivatkozás teszt',
                            enabled: activePrefs.uwuModeEnabled,
                          ),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.open_in_new_rounded,
                              size: 18,
                              color: Theme.of(context).colorScheme.primary),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              uwuLabel(
                                'MenetrendGO mélyhivatkozás teszt',
                                enabled: activePrefs.uwuModeEnabled,
                              ),
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (scope == null) {
      return buildBody(_localPrefs);
    }
    return AnimatedBuilder(
      animation: scope.settings,
      builder: (context, _) => buildBody(_activePrefs(context)),
    );
  }
}

// =============================================================================
// 5. Rendszer, Cache és Naplók
// =============================================================================
class _DevTestToolsSessionStore {
  static const String prefsKey = 'dev_test_tools_unlocked_v1';
  static bool unlocked = false;
}

class DeveloperSystemCacheSubPage extends StatefulWidget {
  final UserProfilePrefs initialPrefs;
  final ValueChanged<UserProfilePrefs>? onPrefsChanged;
  final TokenStorageService? tokenStorage;
  final KretaClient? kretaClient;
  final DashboardData? dashboardData;

  const DeveloperSystemCacheSubPage({
    super.key,
    required this.initialPrefs,
    this.onPrefsChanged,
    this.tokenStorage,
    this.kretaClient,
    this.dashboardData,
  });

  @override
  State<DeveloperSystemCacheSubPage> createState() =>
      _DeveloperSystemCacheSubPageState();
}

class _DeveloperSystemCacheSubPageState
    extends State<DeveloperSystemCacheSubPage> {
  // SHA-256 digest of "milu" verified via package:crypto / shasum -a 256.
  static const String _testToolsPasswordSha256 =
      '073f18f74425caec3f1bfdd02b493dd3d0c34a4a2e5e3c185bbf587ff0c357c2';

  final TextEditingController _passwordController = TextEditingController();
  late bool _testToolsUnlocked = _DevTestToolsSessionStore.unlocked;
  bool _passwordError = false;
  String _version = GitHubUpdaterService.fallbackAppVersion;
  String _buildNumber = GitHubUpdaterService.fallbackBuildNumber;
  bool _clearingCache = false;
  bool _resettingGlow = false;

  TokenStorageService get _storage =>
      widget.tokenStorage ?? const TokenStorageService();

  @override
  void initState() {
    super.initState();
    _loadVersion();
    _loadUnlockedState();
  }

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _loadUnlockedState() async {
    if (_DevTestToolsSessionStore.unlocked) {
      if (!_testToolsUnlocked && mounted) {
        setState(() => _testToolsUnlocked = true);
      }
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getBool(_DevTestToolsSessionStore.prefsKey) ?? false;
      if (saved) {
        _DevTestToolsSessionStore.unlocked = true;
        if (mounted) {
          setState(() => _testToolsUnlocked = true);
        }
      }
    } catch (_) {}
  }

  UserProfilePrefs _currentPrefs(BuildContext context) {
    return AppProvidersScope.maybeOf(context)?.settings.prefs ??
        widget.initialPrefs;
  }

  void _attemptUnlockTestTools(UserProfilePrefs activePrefs) {
    final entered = _passwordController.text.trim();
    final digest = sha256.convert(utf8.encode(entered)).toString();
    if (digest == _testToolsPasswordSha256) {
      HapticFeedback.mediumImpact();
      FocusScope.of(context).unfocus();
      _DevTestToolsSessionStore.unlocked = true;
      unawaited(
        SharedPreferences.getInstance()
            .then((p) => p.setBool(_DevTestToolsSessionStore.prefsKey, true))
            .catchError((_) => false),
      );
      setState(() {
        _testToolsUnlocked = true;
        _passwordError = false;
      });
      TintaToast.success(
        context,
        uwu(
          'Tesztelői eszközök feloldva',
          enabled: activePrefs.uwuModeEnabled,
        ),
      );
    } else {
      HapticFeedback.heavyImpact();
      setState(() => _passwordError = true);
    }
  }

  String _activeAccountKey(BuildContext context) {
    final fromScope = AppProvidersScope.maybeOf(context)
        ?.settings
        .activeAccountKey;
    if (fromScope != null && fromScope.trim().isNotEmpty) return fromScope;
    final fromDash = widget.dashboardData?.activeSession;
    if (fromDash != null) {
      return TokenStorageService.accountKeyForSession(fromDash);
    }
    return 'default';
  }

  Future<DashboardData?> _resolveDashboardForPreview() async {
    if (widget.dashboardData != null) return widget.dashboardData;
    final session = await _storage.loadSession();
    if (session != null) {
      final client = widget.kretaClient ?? KretaClient(storage: _storage);
      try {
        final cached = await client.loadCachedDashboard(session);
        if (cached != null) return cached;
      } catch (_) {
      } finally {
        if (widget.kretaClient == null) client.close();
      }
    }
    return null;
  }

  Future<void> _launchWrappedPreview(
    BuildContext context,
    TintaWrappedPeriod period, {
    UserProfilePrefs? prefsOverride,
  }) async {
    HapticFeedback.mediumImpact();
    final effectivePrefs = prefsOverride ?? _currentPrefs(context);
    final acctKey = _activeAccountKey(context);
    await GradeStreakService.instance.loadConfig(acctKey);
    final resolvedData = await _resolveDashboardForPreview();
    if (!context.mounted) return;
    final completedHwIds = AppProvidersScope.maybeOf(context)
            ?.settings
            .completedHomeworkIds ??
        const <String>{};
    final stats = TintaWrappedService.computeStats(
      period: period,
      data: resolvedData,
      prefs: effectivePrefs,
      accountKey: acctKey,
      allowFallbackMockIfEmpty: true,
      completedHomeworkIds: completedHwIds,
    );
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => TintaWrappedScreen(
          stats: stats,
          prefs: effectivePrefs,
        ),
      ),
    );
  }

  void _applyMonthlyRecapSimulation(
    BuildContext context,
    UserProfilePrefs current,
    bool enabled,
  ) {
    final next = current.withDevMonthlyRecapSimulated(enabled);
    final scope = AppProvidersScope.maybeOf(context);
    if (scope != null) {
      unawaited(scope.settings.updatePrefs(next));
    }
    widget.onPrefsChanged?.call(next);
  }

  Future<void> _sendTestNotification(
    BuildContext context, {
    required KretaNotificationCategory category,
    required String title,
    required String body,
  }) async {
    HapticFeedback.lightImpact();
    try {
      await KretaNotificationService.instance.showNotification(
        notificationId: 9800 + category.index,
        category: category,
        title: title,
        body: body,
      );
      if (!context.mounted) return;
      TintaToast.dismissCurrent();
      TintaToast.success(context, uwu('Teszt értesítés elküldve: $title'));
    } catch (e) {
      if (!context.mounted) return;
      TintaToast.error(context, uwu('Értesítés teszt sikertelen: $e'));
    }
  }

  Future<void> _loadVersion() async {
    try {
      final (ver, buildNum) = await GitHubUpdaterService.getAppVersionInfo();
      if (!mounted) return;
      setState(() {
        _version = ver;
        _buildNumber = buildNum;
      });
    } catch (_) {}
  }

  Future<void> _clearDashboardCache() async {
    if (_clearingCache) return;
    setState(() => _clearingCache = true);
    try {
      final session = await _storage.loadSession();
      if (session != null) {
        await _storage.clearDashboardCache(
          TokenStorageService.accountKeyForSession(session),
        );
      }
      if (!mounted) return;
      TintaToast.success(context, 'Helyi gyorsítótár sikeresen törölve');
    } catch (_) {
      if (!mounted) return;
      TintaToast.error(context, 'Gyorsítótár törlése sikertelen');
    } finally {
      if (mounted) setState(() => _clearingCache = false);
    }
  }

  Future<void> _resetGradeGlowBaseline(UserProfilePrefs activePrefs) async {
    if (_resettingGlow) return;
    setState(() => _resettingGlow = true);
    try {
      final scope = context.getInheritedWidgetOfExactType<AppProvidersScope>();
      if (scope != null) {
        await scope.settings.resetGradeGlowBaseline(
          previewGrades: activePrefs.demoModeEnabled
              ? DemoDataService.instance.buildDemoGrades().take(3)
              : null,
        );
      }
      if (!mounted) return;
      TintaToast.success(
        context,
        'Új jegy ragyogás alapállapota visszaállítva',
      );
    } catch (_) {
      if (mounted) {
        TintaToast.error(context, 'Alapállapot visszaállítása sikertelen');
      }
    } finally {
      if (mounted) setState(() => _resettingGlow = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activePrefs =
        AppProvidersScope.maybeOf(context)?.settings.prefs ?? widget.initialPrefs;
    final theme = Theme.of(context);

    return AdaptiveBackgroundScaffold(
      prefs: activePrefs,
      appBar: buildAdaptiveTransparentAppBar(
        context,
        title: uwu('Rendszer, Cache és Naplók'),
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: EdgeInsets.fromLTRB(
          16 + MediaQuery.paddingOf(context).left,
          adaptiveAppBarTopPadding(context),
          16 + MediaQuery.paddingOf(context).right,
          36 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          const _DevSectionHeader('Alkalmazás és Rendszer Telemetria', icon: Icons.analytics_outlined),
          SoftGlassCard(
            prefs: activePrefs,
            padding: const EdgeInsets.all(16),
            borderRadius: OledTheme.largeRadius,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  uwu('Alkalmazás és Rendszer Telemetria'),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 12),
                _DevInfoRow('Verzió', 'v$_version (+$_buildNumber)'),
                _DevInfoRow('Platform', Platform.operatingSystem),
                _DevInfoRow('OS verzió', Platform.operatingSystemVersion),
                _DevInfoRow(
                  'CPU magok',
                  '${Platform.numberOfProcessors} logikai szál',
                ),
                _DevInfoRow('Téma', activePrefs.themeStyle.name),
                _DevInfoRow(
                  'Aktív módok',
                  [
                    if (activePrefs.minimalistModeEnabled) 'Minimalista',
                    if (activePrefs.demoModeEnabled) 'Demó',
                    if (activePrefs.uwuModeEnabled) 'UwU',
                    if (!activePrefs.minimalistModeEnabled &&
                        !activePrefs.demoModeEnabled &&
                        !activePrefs.uwuModeEnabled)
                      'Alapértelmezett',
                  ].join(', '),
                ),
                if (!isIOSPlatform) ...[
                  const SizedBox(height: 14),
                  TactileBounce(
                    onTap: () {
                      final apkName =
                          GitHubUpdaterService.apkFileNameForTag('v$_version');
                      GitHubUpdaterService.showFrostedUpdateDialog(
                        context,
                        currentVersion: _version,
                        release: GitHubReleaseInfo(
                          tagName: 'v$_version',
                          title: 'Tinta Napló v$_version - Frissítő Előnézet',
                          releaseNotes:
                              '• 120Hz-es fizikai animációk és Hero átmenetek\n'
                                  '• MenetrendGO reggeli/délutáni helyreállítás és Szünet visszaszámláló\n'
                                  '• Többoldalas Fejlesztői Központ, elszigetelt Demó mód és Minimalista javítások\n'
                                  '• Közvetlen GitHub Releases APK letöltés és telepítés ($apkName)',
                          htmlUrl: GitHubUpdaterService.repoUrl,
                          apkDownloadUrl:
                              '${GitHubUpdaterService.repoUrl}/releases/latest/download/$apkName',
                        ),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 12,
                        horizontal: 14,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: theme.dividerColor),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.preview_rounded,
                            size: 18,
                            color: OledTheme.uwuPastelLavender,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            uwu('OTA Frissítő ablak előnézete'),
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          const _DevSectionHeader('Gyorsítótár és Karbantartás', icon: Icons.cleaning_services_outlined),
          SoftGlassCard(
            prefs: activePrefs,
            padding: const EdgeInsets.all(18),
            borderRadius: OledTheme.largeRadius,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  uwu('Gyorsítótár és Állapot Visszaállítás'),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 12),
                RealGlassActionButton(
                  prefs: activePrefs,
                  expandWidth: true,
                  borderRadius: 16,
                  tintColor: Theme.of(context).colorScheme.primary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  onTap: _clearingCache ? null : _clearDashboardCache,
                  fallback: FilledButton.tonalIcon(
                    onPressed: _clearingCache ? null : _clearDashboardCache,
                    icon: _clearingCache
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.cleaning_services_rounded, size: 18),
                    label: Text(
                      uwuLabel(
                        'Helyi dashboard cache törlése',
                        enabled: activePrefs.uwuModeEnabled,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_clearingCache)
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      else
                        Icon(Icons.cleaning_services_rounded,
                            size: 18,
                            color: Theme.of(context).colorScheme.primary),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          uwuLabel(
                            'Helyi dashboard cache törlése',
                            enabled: activePrefs.uwuModeEnabled,
                          ),
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                RealGlassActionButton(
                  prefs: activePrefs,
                  expandWidth: true,
                  borderRadius: 16,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  onTap: _resettingGlow
                      ? null
                      : () => _resetGradeGlowBaseline(activePrefs),
                  fallback: OutlinedButton.icon(
                    onPressed: _resettingGlow
                        ? null
                        : () => _resetGradeGlowBaseline(activePrefs),
                    icon: _resettingGlow
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.auto_awesome_rounded, size: 18),
                    label: Text(
                      uwuLabel(
                        'Új jegy ragyogás alaphelyzetbe állítása',
                        enabled: activePrefs.uwuModeEnabled,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_resettingGlow)
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      else
                        Icon(Icons.auto_awesome_rounded,
                            size: 18,
                            color: Theme.of(context).colorScheme.primary),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          uwuLabel(
                            'Új jegy ragyogás alaphelyzetbe állítása',
                            enabled: activePrefs.uwuModeEnabled,
                          ),
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (!_testToolsUnlocked) ...[
            SoftGlassCard(
              key: const ValueKey<String>('dev-test-tools-lock-card'),
              prefs: activePrefs,
              padding: const EdgeInsets.all(16),
              borderRadius: OledTheme.largeRadius,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      DeveloperIconBubble(
                        icon: Icons.lock_outline_rounded,
                        accentColor: theme.colorScheme.primary,
                        size: 38,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              uwu('Tesztelői eszközök feloldása'),
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                fontSize: 14.5,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              uwu(
                                'Széria, Wrapped előnézet, értesítés teszt és demó mód zárolva',
                              ),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurface
                                    .withValues(alpha: 0.65),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    key: const ValueKey<String>('dev-test-tools-password-input'),
                    controller: _passwordController,
                    scrollPadding: const EdgeInsets.only(bottom: 96.0),
                    obscureText: true,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _attemptUnlockTestTools(activePrefs),
                    onChanged: (_) {
                      if (_passwordError) {
                        setState(() => _passwordError = false);
                      }
                    },
                    decoration: InputDecoration(
                      labelText: uwu('Jelszó'),
                      errorText: _passwordError ? uwu('Hibás jelszó') : null,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    key: const ValueKey<String>('dev-test-tools-unlock-btn'),
                    onPressed: () => _attemptUnlockTestTools(activePrefs),
                    icon: const Icon(Icons.lock_open_rounded, size: 17),
                    label: Text(uwu('Tesztelői eszközök feloldása')),
                  ),
                ],
              ),
            ),
          ] else ...[
            const _DevSectionHeader(
              'Demó mód és Tesztadatok',
              icon: Icons.auto_awesome_rounded,
            ),
            SoftGlassCard(
              prefs: activePrefs,
              padding: const EdgeInsets.symmetric(vertical: 6),
              borderRadius: OledTheme.largeRadius,
              child: _DeveloperCategoryCard(
                key: const ValueKey<String>('dev-hub-tile-demo'),
                prefs: activePrefs,
                icon: Icons.auto_awesome_rounded,
                accent: const Color(0xFF22C55E),
                title: uwu('Demó mód és Tesztadatok'),
                subtitle: uwu('Kovács Bence elszigetelt bemutató adatkészlet'),
                statusBadge: activePrefs.demoModeEnabled ? 'Aktív' : null,
                onTap: () {
                  HapticFeedback.selectionClick();
                  Navigator.of(context).push(
                    SmoothSharedAxisRoute(
                      page: DeveloperDemoModeSubPage(
                        initialPrefs: activePrefs,
                        onPrefsChanged: widget.onPrefsChanged ??
                            (next) {
                              final scope = AppProvidersScope.maybeOf(context);
                              if (scope != null) {
                                unawaited(scope.settings.updatePrefs(next));
                              }
                            },
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 14),
            _DevCollapsibleSection(
              key: const ValueKey<String>('dev-section-notifications-test'),
              prefs: activePrefs,
              icon: Icons.notifications_active_outlined,
              accent: const Color(0xFFEC4899),
              title: uwu('Értesítés tesztelés'),
              subtitle:
                  uwu('Helyi próbaértesítések és Live Activity tesztelése'),
              initiallyExpanded: false,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      RealGlassActionButton(
                        buttonKey:
                            const ValueKey<String>('dev-test-notif-grade'),
                        prefs: activePrefs,
                        borderRadius: 16,
                        tintColor: theme.colorScheme.primary,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        onTap: () => _sendTestNotification(
                          context,
                          category: KretaNotificationCategory.newGrade,
                          title: 'Új jegy: Matematika',
                          body: 'Jeles (5) • Témazáró dolgozat (200%)',
                        ),
                        fallback: FilledButton.tonalIcon(
                          key: const ValueKey<String>('dev-test-notif-grade'),
                          onPressed: () => _sendTestNotification(
                            context,
                            category: KretaNotificationCategory.newGrade,
                            title: 'Új jegy: Matematika',
                            body: 'Jeles (5) • Témazáró dolgozat (200%)',
                          ),
                          icon: const Icon(Icons.grade_rounded, size: 16),
                          label: Text(uwu('Új jegy')),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.grade_rounded,
                              size: 16,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              uwu('Új jegy'),
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                      RealGlassActionButton(
                        buttonKey:
                            const ValueKey<String>('dev-test-notif-exam'),
                        prefs: activePrefs,
                        borderRadius: 16,
                        tintColor: theme.colorScheme.primary,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        onTap: () => _sendTestNotification(
                          context,
                          category: KretaNotificationCategory.newExam,
                          title: 'Új számonkérés: Fizika',
                          body: 'Mechanika témazáró • Holnap 3. óra',
                        ),
                        fallback: FilledButton.tonalIcon(
                          key: const ValueKey<String>('dev-test-notif-exam'),
                          onPressed: () => _sendTestNotification(
                            context,
                            category: KretaNotificationCategory.newExam,
                            title: 'Új számonkérés: Fizika',
                            body: 'Mechanika témazáró • Holnap 3. óra',
                          ),
                          icon: const Icon(
                            Icons.assignment_late_rounded,
                            size: 16,
                          ),
                          label: Text(uwu('Számonkérés')),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.assignment_late_rounded,
                              size: 16,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              uwu('Számonkérés'),
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                      RealGlassActionButton(
                        buttonKey:
                            const ValueKey<String>('dev-test-notif-cancel'),
                        prefs: activePrefs,
                        borderRadius: 16,
                        tintColor: theme.colorScheme.primary,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        onTap: () => _sendTestNotification(
                          context,
                          category: KretaNotificationCategory.cancelledLesson,
                          title: 'Elmaradt óra: Történelem',
                          body: 'Ma • 6. óra • Terem: 208',
                        ),
                        fallback: FilledButton.tonalIcon(
                          key: const ValueKey<String>('dev-test-notif-cancel'),
                          onPressed: () => _sendTestNotification(
                            context,
                            category: KretaNotificationCategory.cancelledLesson,
                            title: 'Elmaradt óra: Történelem',
                            body: 'Ma • 6. óra • Terem: 208',
                          ),
                          icon: const Icon(Icons.event_busy_rounded, size: 16),
                          label: Text(uwu('Elmaradt óra')),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.event_busy_rounded,
                              size: 16,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              uwu('Elmaradt óra'),
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                      RealGlassActionButton(
                        buttonKey:
                            const ValueKey<String>('dev-test-notif-sub'),
                        prefs: activePrefs,
                        borderRadius: 16,
                        tintColor: theme.colorScheme.primary,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        onTap: () => _sendTestNotification(
                          context,
                          category: KretaNotificationCategory.substitution,
                          title: 'Helyettesítés: Angol nyelv',
                          body: '4. óra • Helyettesítő: Kiss Anna • Terem: 112',
                        ),
                        fallback: FilledButton.tonalIcon(
                          key: const ValueKey<String>('dev-test-notif-sub'),
                          onPressed: () => _sendTestNotification(
                            context,
                            category: KretaNotificationCategory.substitution,
                            title: 'Helyettesítés: Angol nyelv',
                            body:
                                '4. óra • Helyettesítő: Kiss Anna • Terem: 112',
                          ),
                          icon: const Icon(Icons.swap_horiz_rounded, size: 16),
                          label: Text(uwu('Helyettesítés')),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.swap_horiz_rounded,
                              size: 16,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              uwu('Helyettesítés'),
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (isAndroidPlatform)
                        RealGlassActionButton(
                          buttonKey: const ValueKey<String>(
                            'dev-test-nowbar-refresh',
                          ),
                          prefs: activePrefs,
                          borderRadius: 16,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          onTap: () async {
                            HapticFeedback.lightImpact();
                            await HomeWidgetSyncService.instance
                                .refreshLiveUpdateNow();
                            if (context.mounted) {
                              TintaToast.info(
                                context,
                                uwu('Now Bar élő frissítés elindítva'),
                              );
                            }
                          },
                          fallback: OutlinedButton.icon(
                            key: const ValueKey<String>(
                              'dev-test-nowbar-refresh',
                            ),
                            onPressed: () async {
                              HapticFeedback.lightImpact();
                              await HomeWidgetSyncService.instance
                                  .refreshLiveUpdateNow();
                              if (context.mounted) {
                                TintaToast.info(
                                  context,
                                  uwu('Now Bar élő frissítés elindítva'),
                                );
                              }
                            },
                            icon: const Icon(Icons.bolt_rounded, size: 16),
                            label: Text(uwu('Now Bar frissítés')),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.bolt_rounded,
                                size: 16,
                                color: theme.colorScheme.primary,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                uwu('Now Bar frissítés'),
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: theme.colorScheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _DevCollapsibleSection(
              key: const ValueKey<String>('dev-section-streak-test'),
              prefs: activePrefs,
              icon: Icons.local_fire_department_rounded,
              accent: const Color(0xFFF97316),
              title: uwu('Széria és Szériamentő tesztelés'),
              subtitle: uwu(
                'Széria növelése, törés szimuláció, Szériamentő és nullázás',
              ),
              initiallyExpanded: true,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                  child: ValueListenableBuilder<int>(
                    valueListenable: GradeStreakService.instance.revision,
                    builder: (ctx, _, __) {
                      final acctKey = _activeAccountKey(ctx);
                      final cfg =
                          GradeStreakService.instance.getCachedConfig(acctKey);
                      final dashData = widget.dashboardData;
                      final snap = GradeStreakService.evaluate(
                        allGrades: dashData?.allGrades ?? const <Grade>[],
                        omissions: dashData?.omissions ?? const <Omission>[],
                        config: cfg,
                        prefs: activePrefs,
                      );
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              GradeStreakHeaderPill(
                                allGrades:
                                    dashData?.allGrades ?? const <Grade>[],
                                omissions:
                                    dashData?.omissions ?? const <Omission>[],
                                accountKey: acctKey,
                                prefs: activePrefs,
                              ),
                              const Spacer(),
                              Text(
                                'Rekord: ${snap.bestStreak}',
                                style: Theme.of(ctx)
                                    .textTheme
                                    .labelMedium
                                    ?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      color: Theme.of(ctx)
                                          .colorScheme
                                          .onSurface
                                          .withValues(alpha: 0.72),
                                    ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                key: const ValueKey<String>(
                                  'dev-streak-plus-one',
                                ),
                                onPressed: () async {
                                  HapticFeedback.lightImpact();
                                  await GradeStreakService.instance
                                      .devIncrementStreak(acctKey);
                                  if (ctx.mounted) {
                                    TintaToast.success(
                                      ctx,
                                      uwu('+1 Széria hozzáadva 🔥'),
                                    );
                                  }
                                },
                                icon: const Icon(
                                  Icons.local_fire_department_rounded,
                                  size: 16,
                                  color: Color(0xFFF97316),
                                ),
                                label: Text(uwu('+1 Streak')),
                              ),
                              OutlinedButton.icon(
                                key: const ValueKey<String>(
                                  'dev-streak-simulate-loss',
                                ),
                                onPressed: () async {
                                  HapticFeedback.mediumImpact();
                                  final latestCfg = await GradeStreakService
                                      .instance
                                      .loadConfig(acctKey);
                                  final latestSnap = GradeStreakService.evaluate(
                                    allGrades:
                                        dashData?.allGrades ?? const <Grade>[],
                                    omissions: dashData?.omissions ??
                                        const <Omission>[],
                                    config: latestCfg,
                                    prefs: activePrefs,
                                  );
                                  if (!ctx.mounted) return;
                                  final riskStreak =
                                      latestSnap.currentStreak > 0
                                          ? latestSnap.currentStreak
                                          : 5;
                                  await showStreakFreezeRestorePrompt(
                                    ctx,
                                    prefs: activePrefs,
                                    streakAtRisk: riskStreak,
                                    availableFreezes:
                                        latestSnap.availableFreezes,
                                    breakingSubject: 'Matematika (Teszt)',
                                    breakingGradeLabel: '2-es',
                                    onApplyFreeze: () async {
                                      await GradeStreakService.instance
                                          .devConsumeSimulatedFreeze(acctKey);
                                      if (ctx.mounted) {
                                        TintaToast.success(
                                          ctx,
                                          uwu(
                                            'Széria megmentve 1 Szériamentővel! ❄️🔥',
                                          ),
                                        );
                                      }
                                    },
                                    onDeclineReset: () async {
                                      await GradeStreakService.instance
                                          .devResetStreak(acctKey);
                                      if (ctx.mounted) {
                                        TintaToast.info(
                                          ctx,
                                          uwu('Széria lenullázva (0)'),
                                        );
                                      }
                                    },
                                  );
                                },
                                icon: const Icon(
                                  Icons.heart_broken_rounded,
                                  size: 16,
                                  color: Color(0xFFEF4444),
                                ),
                                label: Text(uwu('Simulate Streak Loss')),
                              ),
                              OutlinedButton.icon(
                                key: const ValueKey<String>(
                                  'dev-streak-grant-freeze',
                                ),
                                onPressed: () async {
                                  HapticFeedback.lightImpact();
                                  await GradeStreakService.instance
                                      .devGrantFreezeToken(acctKey);
                                  if (ctx.mounted) {
                                    TintaToast.success(
                                      ctx,
                                      uwu(
                                        '+1 Szériamentő jóváírva (hibátlan hét) ❄️',
                                      ),
                                    );
                                  }
                                },
                                icon: const Icon(
                                  Icons.ac_unit_rounded,
                                  size: 16,
                                  color: Color(0xFF38BDF8),
                                ),
                                label: Text(uwu('Grant +1 Szériamentő')),
                              ),
                              OutlinedButton.icon(
                                key:
                                    const ValueKey<String>('dev-streak-reset'),
                                onPressed: () async {
                                  HapticFeedback.lightImpact();
                                  await GradeStreakService.instance
                                      .devResetStreak(acctKey);
                                  if (ctx.mounted) {
                                    TintaToast.info(
                                      ctx,
                                      uwu('Széria alaphelyzetbe állítva'),
                                    );
                                  }
                                },
                                icon: const Icon(
                                  Icons.restart_alt_rounded,
                                  size: 16,
                                ),
                                label: Text(uwu('Reset Streak')),
                              ),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _DevCollapsibleSection(
              key: const ValueKey<String>('dev-section-wrapped-preview'),
              prefs: activePrefs,
              icon: Icons.auto_awesome_rounded,
              accent: const Color(0xFFA855F7),
              title: uwu('Tinta Napló Wrapped előnézet'),
              subtitle: uwu(
                'Félévi, Év végi Wrapped és Havi Összefoglaló azonnali indítása',
              ),
              initiallyExpanded: true,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        key:
                            const ValueKey<String>('dev-wrapped-semester-btn'),
                        onPressed: () => _launchWrappedPreview(
                          context,
                          TintaWrappedPeriod.semester,
                        ),
                        icon: const Icon(
                          Icons.play_circle_outline_rounded,
                          size: 18,
                        ),
                        label: Text(uwu('Félévi Tinta Napló Wrapped')),
                      ),
                      FilledButton.tonalIcon(
                        key: const ValueKey<String>('dev-wrapped-year-btn'),
                        onPressed: () => _launchWrappedPreview(
                          context,
                          TintaWrappedPeriod.endOfYear,
                        ),
                        icon: const Icon(Icons.celebration_rounded, size: 18),
                        label: Text(uwu('Év végi Tinta Napló Wrapped')),
                      ),
                      FilledButton.icon(
                        key: const ValueKey<String>(
                          'dev-wrapped-monthly-sim-btn',
                        ),
                        onPressed: () {
                          final next =
                              activePrefs.withDevMonthlyRecapSimulated(true);
                          _applyMonthlyRecapSimulation(
                            context,
                            activePrefs,
                            true,
                          );
                          _launchWrappedPreview(
                            context,
                            TintaWrappedPeriod.monthly,
                            prefsOverride: next,
                          );
                        },
                        icon: const Icon(Icons.play_arrow_rounded, size: 18),
                        label: Text(
                          uwu('Havi összefoglaló teszt (1. nap szimuláció)'),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  child: TintaSwitchListTile(
                    key: const ValueKey<String>('dev-monthly-sim-switch'),
                    contentPadding: EdgeInsets.zero,
                    prefs: activePrefs,
                    title: Text(
                      uwu('1. napos Play gomb szimuláció (Főoldal)'),
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      uwu(
                        'Megjeleníti a Play ikont a Széria mellett a Főoldalon',
                      ),
                      style: TextStyle(
                        fontSize: 11.5,
                        color: theme.colorScheme.onSurface
                            .withValues(alpha: 0.65),
                      ),
                    ),
                    value: activePrefs.devMonthlyRecapSimulated,
                    onChanged: (val) => _applyMonthlyRecapSimulation(
                      context,
                      activePrefs,
                      val,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _DevInfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _DevInfoRow(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child: Text(
              uwuLabel(label),
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurface.withValues(alpha: 0.62),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              uwuLabel(value),
              textAlign: TextAlign.right,
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
