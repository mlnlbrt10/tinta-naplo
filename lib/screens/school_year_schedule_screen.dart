import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:kreta_api/kreta_api.dart';
import 'package:url_launcher/url_launcher.dart';

import '../providers/app_providers.dart';
import '../services/school_year_schedule_service.dart';
import '../services/token_storage_service.dart';
import '../theme/oled_theme.dart';
import '../utils/platform_support.dart';
import '../utils/uwu_helper.dart';
import '../widgets/animation_helpers.dart';
import '../widgets/christmas_snowfall_overlay.dart';
import '../widgets/frosted_inspection_modal.dart';
import '../widgets/glass_card.dart';
import '../widgets/real_liquid_glass.dart';
import '../widgets/tinta_liquid_glass.dart';
import '../widgets/tinta_pull_to_refresh.dart';
import '../widgets/tinta_toast.dart';

enum _ScheduleFilter {
  all('Összes', 'all'),
  breaks('Szünetek', 'breaks'),
  academic('Időszakok / Vizsgák', 'academic');

  final String label;
  final String keySuffix;
  const _ScheduleFilter(this.label, this.keySuffix);

  bool matches(SchoolYearEvent e) => switch (this) {
        _ScheduleFilter.all => true,
        _ScheduleFilter.breaks =>
          e.category == SchoolYearEventCategory.szunetek ||
              e.type == SchoolYearEventType.schoolBreak ||
              e.type == SchoolYearEventType.nationalHoliday,
        _ScheduleFilter.academic =>
          e.isSchoolSpecific ||
              e.category == SchoolYearEventCategory.vizsgakErettsegi ||
              e.category == SchoolYearEventCategory.munkanapAthelyezesek ||
              e.category == SchoolYearEventCategory.tanitasNelkuliNapok ||
              e.category == SchoolYearEventCategory.iskolaiProgramok ||
              e.category == SchoolYearEventCategory.szuloiFogadoora ||
              e.type == SchoolYearEventType.workingSaturday ||
              e.type == SchoolYearEventType.specialDay,
      };
}

class _TermProgressSnapshot {
  final String termLabel;
  final double termProgress;
  final double yearProgress;
  final DateTime firstTermEnd;

  const _TermProgressSnapshot({
    required this.termLabel,
    required this.termProgress,
    required this.yearProgress,
    required this.firstTermEnd,
  });
}

/// Clean, scannable "Tanév rendje" viewer accessible from the Profile sheet
/// featuring a hero countdown + semester progress card, segmented filters,
/// chronological I./II. félév timeline cards, full-viewport pull-to-refresh,
/// school website URL override, and custom event management.
class SchoolYearScheduleScreen extends StatefulWidget {
  final Student? student;
  final String instituteCode;
  final UserProfilePrefs prefs;
  final SchoolYearScheduleService? scheduleService;
  final DateTime Function()? clock;

  const SchoolYearScheduleScreen({
    super.key,
    required this.student,
    required this.instituteCode,
    required this.prefs,
    this.scheduleService,
    this.clock,
  });

  @override
  State<SchoolYearScheduleScreen> createState() =>
      _SchoolYearScheduleScreenState();
}

class _SchoolYearScheduleScreenState extends State<SchoolYearScheduleScreen> {
  static const List<String> _huShortMonths = <String>[
    '',
    'JAN',
    'FEB',
    'MÁR',
    'ÁPR',
    'MÁJ',
    'JÚN',
    'JÚL',
    'AUG',
    'SZE',
    'OKT',
    'NOV',
    'DEC',
  ];

  SchoolYearScheduleService get _service =>
      widget.scheduleService ?? SchoolYearScheduleService.instance;

  final DateFormat _dateFormat = DateFormat('yyyy. MM. dd.');
  final DateFormat _shortFormat = DateFormat('MM. dd.');
  final DateFormat _syncFormat = DateFormat('yyyy. MM. dd. HH:mm');

  SchoolYearSchedule? _schedule;
  String? _customUrl;
  String? _pinnedCountdownEventId;
  Set<SchoolYearEventCategory> _hiddenCategories = <SchoolYearEventCategory>{};
  Set<String> _hiddenEventIds = <String>{};
  bool _loading = true;
  bool _refreshing = false;
  bool _pastEventsExpanded = false;
  _ScheduleFilter _selectedFilter = _ScheduleFilter.all;

  void _selectFilter(_ScheduleFilter next) {
    if (_selectedFilter == next) return;
    HapticFeedback.selectionClick();
    setState(() => _selectedFilter = next);
  }

  DateTime _now() => widget.clock?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    unawaited(_initialLoad());
  }

  Future<void> _initialLoad() async {
    final cached = await _service.loadCachedOrFallback(
      student: widget.student,
      instituteCode: widget.instituteCode,
      nowOverride: _now(),
    );
    final customUrl =
        await _service.loadCustomUrlOverride(widget.instituteCode);
    final hidden =
        await _service.loadHiddenCategories(widget.instituteCode);
    final hiddenIds =
        await _service.loadHiddenEventIds(widget.instituteCode);
    final pinned =
        await _service.loadPinnedCountdownEventId(widget.instituteCode);
    if (!mounted) return;
    setState(() {
      _schedule = cached;
      _customUrl = customUrl;
      _hiddenCategories = hidden;
      _hiddenEventIds = hiddenIds;
      _pinnedCountdownEventId = pinned;
      _loading = false;
    });

    // Silently refresh from school website / national calendar if stale.
    unawaited(_refreshSchedule(forceRefresh: false, showFeedback: false));
  }

  Future<void> _toggleCategory(SchoolYearEventCategory category) async {
    HapticFeedback.selectionClick();
    final next = Set<SchoolYearEventCategory>.from(_hiddenCategories);
    if (next.contains(category)) {
      next.remove(category);
    } else {
      next.add(category);
    }
    setState(() => _hiddenCategories = next);
    await _service.saveHiddenCategories(widget.instituteCode, next);
  }

  Future<void> _setPinnedCountdownEvent(String? eventId) async {
    HapticFeedback.selectionClick();
    setState(() => _pinnedCountdownEventId = eventId);
    await _service.savePinnedCountdownEventId(widget.instituteCode, eventId);
  }

  Future<void> _openCountdownTargetPickerSheet(
    SchoolYearSchedule schedule,
    DateTime now,
    UserProfilePrefs prefs,
  ) async {
    HapticFeedback.lightImpact();
    final d = DateUtils.dateOnly(now.toLocal());
    final upcoming = schedule.events
        .where((e) => !e.isPastOn(d) && !_hiddenEventIds.contains(e.id))
        .toList()
      ..sort((a, b) => a.startDate.compareTo(b.startDate));
    final autoClosest = _service.resolveCountdownEvent(
      schedule,
      now,
      pinnedEventId: null,
      hiddenCategories: _hiddenCategories,
      hiddenEventIds: _hiddenEventIds,
    );

    final picked = await showFloatingGlassSheet<String?>(
      context: context,
      prefs: prefs,
      builder: (sheetCtx) {
        final theme = Theme.of(sheetCtx);
        final scheme = theme.colorScheme;
        final isDark = theme.brightness == Brightness.dark;
        final closeMode = prefs.modalCloseMode;
        final uwuOn = prefs.uwuModeEnabled;
        final isAuto = _pinnedCountdownEventId == null;

        return ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 520,
            maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.82,
          ),
          child: FrostedBottomSheetSurface(
            key: const ValueKey<String>('school-year-countdown-target-sheet'),
            prefs: prefs,
            showDragHandle: true,
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Icon(
                        Icons.push_pin_rounded,
                        size: 18,
                        color: scheme.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        uwuLabel('Visszaszámlálás célpontja', enabled: uwuOn),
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
                const SizedBox(height: 12),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    physics: const FloatingSheetScrollPhysics(
                      parent: AlwaysScrollableScrollPhysics(),
                    ),
                    children: [
                      TactileBounce(
                        key: const ValueKey<String>('countdown-target-auto'),
                        pressedScale: 0.98,
                        onTap: () => Navigator.of(sheetCtx).pop('auto'),
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: isAuto
                                ? scheme.primary
                                    .withValues(alpha: isDark ? 0.18 : 0.12)
                                : scheme.onSurface.withValues(alpha: 0.04),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isAuto
                                  ? scheme.primary
                                  : scheme.outlineVariant.withValues(alpha: 0.4),
                              width: isAuto ? 1.4 : 1.0,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.auto_awesome_rounded,
                                size: 18,
                                color: isAuto
                                    ? scheme.primary
                                    : scheme.onSurface.withValues(alpha: 0.7),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      uwuLabel(
                                        'Automatikus (legközelebbi)',
                                        enabled: uwuOn,
                                      ),
                                      style:
                                          theme.textTheme.labelLarge?.copyWith(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    if (autoClosest != null)
                                      Text(
                                        uwuLabel(
                                          'Most: ${autoClosest.title}',
                                          enabled: uwuOn,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style:
                                            theme.textTheme.labelSmall?.copyWith(
                                          color: scheme.onSurface
                                              .withValues(alpha: 0.62),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              if (isAuto)
                                Icon(
                                  Icons.check_circle_rounded,
                                  size: 18,
                                  color: scheme.primary,
                                ),
                            ],
                          ),
                        ),
                      ),
                      for (final ev in upcoming)
                        TactileBounce(
                          key: ValueKey<String>('countdown-target-${ev.id}'),
                          pressedScale: 0.98,
                          onTap: () => Navigator.of(sheetCtx).pop(ev.id),
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 7),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: _pinnedCountdownEventId == ev.id
                                  ? ev.category.color
                                      .withValues(alpha: isDark ? 0.18 : 0.12)
                                  : scheme.onSurface.withValues(alpha: 0.035),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: _pinnedCountdownEventId == ev.id
                                    ? ev.category.color
                                    : scheme.outlineVariant
                                        .withValues(alpha: 0.32),
                                width:
                                    _pinnedCountdownEventId == ev.id ? 1.4 : 1.0,
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 28,
                                  height: 28,
                                  decoration: BoxDecoration(
                                    color: ev.category.color
                                        .withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Icon(
                                    ev.category.icon,
                                    size: 15,
                                    color: OledTheme.semanticForeground(
                                      ev.category.color,
                                      theme.brightness,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        uwuLabel(ev.title, enabled: uwuOn),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.labelMedium
                                            ?.copyWith(
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      Text(
                                        '${_formatCompactRange(ev)} • ${ev.category.shortLabel}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style:
                                            theme.textTheme.labelSmall?.copyWith(
                                          fontSize: 11,
                                          color: scheme.onSurface
                                              .withValues(alpha: 0.62),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  ev.isOngoingOn(now)
                                      ? '${ev.daysRemaining(now)}n'
                                      : (ev.daysUntil(now) == 0
                                          ? 'Ma'
                                          : '${ev.daysUntil(now)}n'),
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    fontWeight: FontWeight.w900,
                                    color: OledTheme.semanticForeground(
                                      ev.category.color,
                                      theme.brightness,
                                    ),
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                if (_pinnedCountdownEventId == ev.id) ...[
                                  const SizedBox(width: 6),
                                  Icon(
                                    Icons.check_circle_rounded,
                                    size: 16,
                                    color: ev.category.color,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (closeMode.showBottomButton) ...[
                  const SizedBox(height: 10),
                  PopupBottomCloseButton(
                    onTap: () => Navigator.of(sheetCtx).pop(),
                    uwuEnabled: uwuOn,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );

    if (picked == null || !mounted) return;
    await _setPinnedCountdownEvent(picked == 'auto' ? null : picked);
  }

  String _formatCompactRange(SchoolYearEvent event) {
    final s = _shortFormat.format(event.startDate.toLocal());
    if (DateUtils.dateOnly(event.startDate) ==
        DateUtils.dateOnly(event.endDate)) {
      return s;
    }
    final e = _shortFormat.format(event.endDate.toLocal());
    return '$s - $e';
  }

  Future<void> _refreshSchedule({
    bool forceRefresh = true,
    bool showFeedback = true,
  }) async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      final fresh = await _service.fetchSchedule(
        student: widget.student,
        instituteCode: widget.instituteCode,
        customUrlOverride: _customUrl,
        forceRefresh: forceRefresh,
        nowOverride: _now(),
      );
      if (!mounted) return;
      setState(() {
        _schedule = fresh;
        _refreshing = false;
      });
      if (showFeedback) {
        TintaToast.success(
          context,
          uwu('Tanév rendje frissítve (${fresh.sourceLabel})'),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _refreshing = false);
      }
    }
  }

  Future<void> _openExternalUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null) return;
    HapticFeedback.selectionClick();
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (!mounted) return;
      TintaToast.info(context, uwu('A hivatkozás nem nyitható meg: $rawUrl'));
    }
  }

  Future<void> _openCustomUrlDialog() async {
    HapticFeedback.selectionClick();
    final activePrefs =
        AppProvidersScope.maybeOf(context)?.settings.prefs ?? widget.prefs;
    final result = await showFloatingGlassSheet<String?>(
      context: context,
      builder: (_) => _CustomUrlSheetContent(
        initialUrl: _customUrl ?? '',
        hasOverride: _customUrl != null && _customUrl!.isNotEmpty,
        prefs: activePrefs,
      ),
    );
    if (result == null || !mounted) return;
    await _service.saveCustomUrlOverride(widget.instituteCode, result);
    setState(() => _customUrl = result.isEmpty ? null : result);
    await _refreshSchedule(forceRefresh: true, showFeedback: true);
  }

  Future<void> _openAddCustomEventDialog() async {
    HapticFeedback.selectionClick();
    final activePrefs =
        AppProvidersScope.maybeOf(context)?.settings.prefs ?? widget.prefs;
    final saved = await showFloatingGlassSheet<SchoolYearEvent?>(
      context: context,
      builder: (_) => _CustomEventSheetContent(
        initialStartDate: DateUtils.dateOnly(_now().add(const Duration(days: 1))),
        shortFormat: _shortFormat,
        prefs: activePrefs,
      ),
    );
    if (saved == null || !mounted) return;
    await _service.addCustomEvent(widget.instituteCode, saved);
    final updated = await _service.loadCachedOrFallback(
      student: widget.student,
      instituteCode: widget.instituteCode,
      nowOverride: _now(),
    );
    if (!mounted) return;
    setState(() => _schedule = updated);
    TintaToast.success(context, uwu('Saját esemény mentve'));
  }

  Future<void> _deleteCustomEvent(SchoolYearEvent event) async {
    HapticFeedback.lightImpact();
    await _service.removeCustomEvent(widget.instituteCode, event.id);
    final updated = await _service.loadCachedOrFallback(
      student: widget.student,
      instituteCode: widget.instituteCode,
      nowOverride: _now(),
    );
    if (!mounted) return;
    setState(() => _schedule = updated);
    TintaToast.info(context, uwu('Egyéni esemény törölve'));
  }

  Future<void> _hideBuiltInEvent(SchoolYearEvent event) async {
    HapticFeedback.lightImpact();
    final next = Set<String>.from(_hiddenEventIds)..add(event.id);
    final clearPin = _pinnedCountdownEventId == event.id;
    setState(() {
      _hiddenEventIds = next;
      if (clearPin) _pinnedCountdownEventId = null;
    });
    await _service.saveHiddenEventIds(widget.instituteCode, next);
    if (clearPin) {
      await _service.savePinnedCountdownEventId(widget.instituteCode, null);
    }
    if (!mounted) return;
    TintaToast.info(
      context,
      uwu('Esemény elrejtve. A felső menüből bármikor visszaállítható.'),
    );
  }

  Future<void> _restoreHiddenEvent(String eventId) async {
    HapticFeedback.selectionClick();
    final next = Set<String>.from(_hiddenEventIds)..remove(eventId);
    setState(() => _hiddenEventIds = next);
    await _service.saveHiddenEventIds(widget.instituteCode, next);
  }

  Future<void> _restoreAllHiddenEvents() async {
    HapticFeedback.lightImpact();
    setState(() => _hiddenEventIds = <String>{});
    await _service.restoreAllHiddenEvents(widget.instituteCode);
    if (!mounted) return;
    TintaToast.success(context, uwu('Minden rejtett esemény visszaállítva'));
  }

  Future<void> _openRestoreHiddenEventsSheet(UserProfilePrefs prefs) async {
    final schedule = _schedule;
    if (schedule == null) return;
    HapticFeedback.lightImpact();
    await showFloatingGlassSheet<void>(
      context: context,
      prefs: prefs,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            final theme = Theme.of(sheetCtx);
            final scheme = theme.colorScheme;
            final uwuOn = prefs.uwuModeEnabled;
            final hiddenEvents = schedule.events
                .where((e) => _hiddenEventIds.contains(e.id))
                .toList()
              ..sort((a, b) => a.startDate.compareTo(b.startDate));
            final orphanedCount =
                (_hiddenEventIds.length - hiddenEvents.length).clamp(0, 999);

            return ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 520,
                maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.78,
              ),
              child: FrostedBottomSheetSurface(
                key: const ValueKey<String>(
                  'school-year-restore-hidden-sheet',
                ),
                prefs: prefs,
                showDragHandle: true,
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: scheme.primary.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Icon(
                            Icons.restore_rounded,
                            size: 19,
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
                                  'Rejtett események (${_hiddenEventIds.length})',
                                  enabled: uwuOn,
                                ),
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              Text(
                                uwuLabel(
                                  'Visszaállíthatod a korábban elrejtett eseményeket',
                                  enabled: uwuOn,
                                ),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: scheme.onSurface
                                      .withValues(alpha: 0.64),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (prefs.modalCloseMode.showTopX)
                          PopupTopCloseButton(
                            onTap: () => Navigator.of(sheetCtx).pop(),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (hiddenEvents.isEmpty && orphanedCount == 0)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Text(
                          uwuLabel(
                            'Nincs elrejtett esemény.',
                            enabled: uwuOn,
                          ),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurface.withValues(alpha: 0.65),
                          ),
                        ),
                      )
                    else ...[
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: hiddenEvents.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (ctx, idx) {
                            final ev = hiddenEvents[idx];
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerHigh,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: scheme.outlineVariant
                                      .withValues(alpha: 0.55),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          uwuLabel(ev.title, enabled: uwuOn),
                                          style: theme.textTheme.labelLarge
                                              ?.copyWith(
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          _formatRange(ev),
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                            color: scheme.onSurface
                                                .withValues(alpha: 0.64),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  TextButton.icon(
                                    key: ValueKey<String>(
                                      'school-year-restore-item-${ev.id}',
                                    ),
                                    onPressed: () async {
                                      await _restoreHiddenEvent(ev.id);
                                      if (!sheetCtx.mounted) return;
                                      if (_hiddenEventIds.isEmpty) {
                                        Navigator.of(sheetCtx).pop();
                                      } else {
                                        setSheetState(() {});
                                      }
                                    },
                                    icon: const Icon(
                                      Icons.restore_rounded,
                                      size: 16,
                                    ),
                                    label: Text(
                                      uwuLabel('Visszaállít', enabled: uwuOn),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.tonalIcon(
                        key: const ValueKey<String>(
                          'school-year-restore-all-btn',
                        ),
                        onPressed: () async {
                          await _restoreAllHiddenEvents();
                          if (sheetCtx.mounted) {
                            Navigator.of(sheetCtx).pop();
                          }
                        },
                        icon: const Icon(Icons.restore_rounded, size: 18),
                        label: Text(
                          uwuLabel(
                            'Összes rejtett esemény visszaállítása',
                            enabled: uwuOn,
                          ),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  String _formatRange(SchoolYearEvent event) {
    final s = _dateFormat.format(event.startDate.toLocal());
    if (DateUtils.dateOnly(event.startDate) ==
        DateUtils.dateOnly(event.endDate)) {
      return s;
    }
    final e = _dateFormat.format(event.endDate.toLocal());
    return '$s - $e (${event.durationDays} nap)';
  }

  _TermProgressSnapshot _computeTermProgress(
    SchoolYearSchedule schedule,
    DateTime now,
  ) {
    final localNow = DateUtils.dateOnly(now.toLocal());
    final parts = schedule.schoolYearLabel.split('/');
    final startYear = int.tryParse(parts.first) ??
        SchoolYearScheduleService.resolveSchoolYearStart(localNow);
    final yearStart = DateTime(startYear, 9, 1);
    DateTime firstTermEnd = DateTime(startYear + 1, 1, 23);
    DateTime yearEnd = DateTime(startYear + 1, 6, 15);

    for (final ev in schedule.events) {
      final lower = ev.title.toLowerCase();
      if ((lower.contains('félév') || lower.contains('felev')) &&
          (lower.contains('vége') ||
              lower.contains('vege') ||
              lower.contains('zár') ||
              lower.contains('zar')) &&
          ev.endDate.month == 1) {
        firstTermEnd = DateUtils.dateOnly(ev.endDate.toLocal());
      } else if ((lower.contains('utolsó tanítási') ||
              lower.contains('utolso tanitasi') ||
              lower.contains('tanév vége') ||
              lower.contains('tanev vege')) &&
          ev.endDate.month == 6) {
        yearEnd = DateUtils.dateOnly(ev.endDate.toLocal());
      }
    }

    final isFirstTerm = !localNow.isAfter(firstTermEnd);
    final termStart =
        isFirstTerm ? yearStart : firstTermEnd.add(const Duration(days: 1));
    final termEnd = isFirstTerm ? firstTermEnd : yearEnd;

    double ratio(DateTime start, DateTime end) {
      if (!localNow.isAfter(start)) return 0.0;
      if (!localNow.isBefore(end)) return 1.0;
      final startUtc = DateTime.utc(start.year, start.month, start.day);
      final endUtc = DateTime.utc(end.year, end.month, end.day);
      final nowUtc = DateTime.utc(localNow.year, localNow.month, localNow.day);
      final span = endUtc.difference(startUtc).inDays;
      if (span <= 0) return 0.0;
      return (nowUtc.difference(startUtc).inDays / span).clamp(0.0, 1.0);
    }

    return _TermProgressSnapshot(
      termLabel: isFirstTerm ? 'I. félév' : 'II. félév',
      termProgress: ratio(termStart, termEnd),
      yearProgress: schedule.schoolYearProgress(localNow),
      firstTermEnd: firstTermEnd,
    );
  }

  String _monthAbbr(DateTime dt) =>
      _huShortMonths[dt.toLocal().month.clamp(1, 12)];

  String _formatDatePillSemantics(SchoolYearEvent event) {
    final s = event.startDate.toLocal();
    final e = event.endDate.toLocal();
    if (DateUtils.dateOnly(s) == DateUtils.dateOnly(e)) {
      return '${_monthAbbr(s)} ${s.day}';
    }
    if (s.month == e.month) {
      return '${_monthAbbr(s)} ${s.day} - ${e.day}';
    }
    return '${_monthAbbr(s)} ${s.day} - ${_monthAbbr(e)} ${e.day}';
  }

  Future<void> _openCategoryFilterSheet(
    List<SchoolYearEventCategory> categories,
    UserProfilePrefs prefs,
  ) async {
    HapticFeedback.lightImpact();
    await showFloatingGlassSheet<void>(
      context: context,
      prefs: prefs,
      barrierColor: resolveSoftBlurBarrierColor(context, prefs: prefs),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (innerCtx, setSheetState) {
            final theme = Theme.of(innerCtx);
            final scheme = theme.colorScheme;
            final uwuOn = prefs.uwuModeEnabled;
            final closeMode = prefs.modalCloseMode;
            return ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 520,
                maxHeight: MediaQuery.sizeOf(innerCtx).height * 0.78,
              ),
              child: FrostedBottomSheetSurface(
                key: const ValueKey<String>('school-year-categories-sheet'),
                prefs: prefs,
                showDragHandle: true,
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            uwuLabel('Kategóriák szűrése', enabled: uwuOn),
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        if (_hiddenCategories.isNotEmpty)
                          RealGlassActionButton(
                            prefs: prefs,
                            borderRadius: 999,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            onTap: () async {
                              setState(() => _hiddenCategories = {});
                              setSheetState(() {});
                              await _service.saveHiddenCategories(
                                widget.instituteCode,
                                const <SchoolYearEventCategory>{},
                              );
                            },
                            fallback: TextButton(
                              onPressed: () async {
                                setState(() => _hiddenCategories = {});
                                setSheetState(() {});
                                await _service.saveHiddenCategories(
                                  widget.instituteCode,
                                  const <SchoolYearEventCategory>{},
                                );
                              },
                              child: Text(
                                uwuLabel('Összes mutatása', enabled: uwuOn),
                              ),
                            ),
                            child: Text(
                              uwuLabel('Összes mutatása', enabled: uwuOn),
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: scheme.primary,
                              ),
                            ),
                          ),
                        if (closeMode.showTopX)
                          PopupTopCloseButton(
                            onTap: () => Navigator.of(sheetCtx).pop(),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final cat in categories)
                          Builder(
                            builder: (_) {
                              final visible = !_hiddenCategories.contains(cat);
                              final catColor = OledTheme.semanticForeground(
                                cat.color,
                                theme.brightness,
                              );
                              return FilterChip(
                                key: ValueKey<String>(
                                  'school-year-cat-toggle-${cat.name}',
                                ),
                                selected: visible,
                                avatar: Icon(
                                  cat.icon,
                                  size: 15,
                                  color: visible
                                      ? catColor
                                      : scheme.onSurface.withValues(alpha: 0.4),
                                ),
                                label: Text(
                                  uwuLabel(cat.label, enabled: uwuOn),
                                  style: TextStyle(
                                    fontWeight: visible
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                                onSelected: (_) async {
                                  await _toggleCategory(cat);
                                  setSheetState(() {});
                                },
                              );
                            },
                          ),
                      ],
                    ),
                    if (closeMode.showBottomButton) ...[
                      const SizedBox(height: 14),
                      PopupBottomCloseButton(
                        onTap: () => Navigator.of(sheetCtx).pop(),
                        uwuEnabled: uwuOn,
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final activePrefs =
        AppProvidersScope.maybeOf(context)?.settings.prefs ?? widget.prefs;
    final uwuOn = activePrefs.uwuModeEnabled;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final now = _now();

    final schedule = _schedule;
    final countdownEvent = schedule != null
        ? _service.resolveCountdownEvent(
            schedule,
            now,
            pinnedEventId: _pinnedCountdownEventId,
            hiddenCategories: _hiddenCategories,
            hiddenEventIds: _hiddenEventIds,
          )
        : null;
    final resolvedPdfUrl = schedule?.pdfUrl ??
        ((schedule?.sourceUrl ?? '').toLowerCase().endsWith('.pdf')
            ? schedule?.sourceUrl
            : null);
    final availableCategories = schedule == null
        ? const <SchoolYearEventCategory>[]
        : SchoolYearEventCategory.values
            .where((cat) => schedule.events.any((e) => e.category == cat))
            .toList();

    final hasAmbientBackdrop = ChristmasAndBackgroundOverlay.hasAmbientBackdrop(
      context,
      activePrefs,
    );
    final liquidGlass = resolveLiquidGlassEnabled(activePrefs);
    final isDark = theme.brightness == Brightness.dark;
    final appBarBorderColor = scheme.outlineVariant.withValues(
      alpha: isDark ? 0.24 : 0.36,
    );

    final Widget appBarFlexibleSpace;
    if (liquidGlass) {
      final tintColor = (isDark
              ? scheme.surfaceContainerHigh
              : theme.scaffoldBackgroundColor)
          .withValues(alpha: isDark ? 0.64 : 0.76);
      appBarFlexibleSpace = RepaintBoundary(
        child: ClipRect(
          child: NativeIosLiquidGlassSurface.shouldUseNativeView
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    NativeIosLiquidGlassSurface(
                      borderRadius: BorderRadius.zero,
                      tintColor: scheme.primary,
                      tintOpacity: 0.12,
                      isDark: isDark,
                      isOled: OledTheme.isPureOledTheme(theme),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: appBarBorderColor, width: 0.7),
                        ),
                      ),
                    ),
                  ],
                )
              : DecoratedBox(
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF111413).withValues(alpha: 0.94)
                        : tintColor.withValues(alpha: 0.94),
                    border: Border(
                      bottom: BorderSide(color: appBarBorderColor, width: 0.7),
                    ),
                  ),
                  child: const SizedBox.expand(),
                ),
        ),
      );
    } else {
      appBarFlexibleSpace = DecoratedBox(
        decoration: BoxDecoration(
          color: hasAmbientBackdrop
              ? theme.scaffoldBackgroundColor.withValues(alpha: 0.94)
              : theme.scaffoldBackgroundColor,
          border: Border(
            bottom: BorderSide(color: appBarBorderColor, width: 0.7),
          ),
        ),
        child: const SizedBox.expand(),
      );
    }

    final termProgress =
        schedule != null ? _computeTermProgress(schedule, now) : null;
    final filteredEvents = schedule == null
        ? const <SchoolYearEvent>[]
        : (schedule.events
              .where(
                (e) =>
                    _selectedFilter.matches(e) &&
                    !_hiddenCategories.contains(e.category) &&
                    !_hiddenEventIds.contains(e.id),
              )
              .toList()
            ..sort((a, b) => a.startDate.compareTo(b.startDate)));

    final pastEvents = <SchoolYearEvent>[];
    final firstTermEvents = <SchoolYearEvent>[];
    final secondTermEvents = <SchoolYearEvent>[];
    if (termProgress != null) {
      for (final ev in filteredEvents) {
        if (ev.isPastOn(now)) {
          pastEvents.add(ev);
          continue;
        }
        final evStart = DateUtils.dateOnly(ev.startDate.toLocal());
        if (!evStart.isAfter(termProgress.firstTermEnd)) {
          firstTermEvents.add(ev);
        } else {
          secondTermEvents.add(ev);
        }
      }
    }

    return ChristmasAndBackgroundOverlay(
      prefs: activePrefs,
      child: Scaffold(
        backgroundColor: hasAmbientBackdrop ? Colors.transparent : null,
        extendBodyBehindAppBar: false,
        appBar: AppBar(
          title: Text(uwu('Tanév rendje', enabled: uwuOn)),
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          scrolledUnderElevation: 0,
          elevation: 0,
          foregroundColor: scheme.onSurface,
          systemOverlayStyle: OledTheme.systemOverlayStyleForBrightness(
            theme.brightness,
          ),
          flexibleSpace: appBarFlexibleSpace,
          actions: [
            if (_hiddenEventIds.isNotEmpty)
              IconButton(
                key: const ValueKey<String>('school-year-restore-hidden-btn'),
                tooltip: uwu(
                  'Rejtett események visszaállítása (${_hiddenEventIds.length})',
                  enabled: uwuOn,
                ),
                onPressed: () => _openRestoreHiddenEventsSheet(activePrefs),
                icon: Badge.count(
                  count: _hiddenEventIds.length,
                  child: const Icon(Icons.restore_rounded),
                ),
              ),
            IconButton(
              key: const ValueKey<String>('school-year-add-event-btn'),
              tooltip: uwu('Saját nap hozzáadása', enabled: uwuOn),
              onPressed: _openAddCustomEventDialog,
              icon: const Icon(Icons.add_rounded),
            ),
            IconButton(
              key: const ValueKey<String>('school-year-refresh-btn'),
              tooltip: uwu('Frissítés', enabled: uwuOn),
              onPressed: _refreshing
                  ? null
                  : () {
                      HapticFeedback.lightImpact();
                      _refreshSchedule(forceRefresh: true, showFeedback: true);
                    },
              icon: _refreshing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: VerticalScrollEdgeFades(
          prefs: activePrefs,
          topHeaderHeight: 0,
          topFeatherHeight: 22,
          bottomFadeHeight: 28,
          scrollDrivenTopFeather: true,
          child: ClipRect(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: _loading || schedule == null || termProgress == null
                  ? const Center(child: CircularProgressIndicator())
                  : TintaPullToRefresh(
                      key: const ValueKey<String>(
                        'school-year-refresh-indicator',
                      ),
                      displacement: 64.0,
                      edgeOffset: 8.0,
                      notificationPredicate: (notification) =>
                          notification.depth == 0 &&
                          notification.metrics.axis == Axis.vertical,
                      onRefresh: () => _refreshSchedule(
                        forceRefresh: true,
                        showFeedback: true,
                      ),
                      child: ElasticOverscrollStretchWrapper(
                        child: CustomScrollView(
                          key: const ValueKey<String>(
                            'school-year-scroll-view',
                          ),
                          scrollCacheExtent:
                              const ScrollCacheExtent.pixels(600),
                          physics: const AlwaysScrollableScrollPhysics(
                            parent: BouncingScrollPhysics(),
                          ),
                          slivers: [
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                          sliver: SliverToBoxAdapter(
                            child: ChristmasSnowCap(
                              enabled: activePrefs.christmasModeEnabled,
                              borderRadius: OledTheme.largeRadius,
                              child: _buildHeroCard(
                                theme: theme,
                                scheme: scheme,
                                prefs: activePrefs,
                                schedule: schedule,
                                countdownEvent: countdownEvent,
                                termProgress: termProgress,
                                resolvedPdfUrl: resolvedPdfUrl,
                                isPinned: _pinnedCountdownEventId != null &&
                                    countdownEvent?.id == _pinnedCountdownEventId,
                                now: now,
                              ),
                            ),
                          ),
                        ),
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                          sliver: SliverToBoxAdapter(
                            child: _buildFilterBar(
                              theme: theme,
                              scheme: scheme,
                              prefs: activePrefs,
                              availableCategories: availableCategories,
                              uwuOn: uwuOn,
                            ),
                          ),
                        ),
                        if (filteredEvents.isEmpty)
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                            sliver: SliverToBoxAdapter(
                              child: SoftGlassCard(
                                prefs: activePrefs,
                                padding: const EdgeInsets.all(16),
                                borderRadius: OledTheme.cardRadius,
                                child: Text(
                                  uwuLabel(
                                    _hiddenCategories.isNotEmpty
                                        ? 'Minden kategória rejtve van ebben a nézetben. Kapcsold vissza a kategóriákat!'
                                        : 'Nincs megjeleníthető esemény ebben a szűrőben.',
                                    enabled: uwuOn,
                                  ),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurface
                                        .withValues(alpha: 0.72),
                                  ),
                                ),
                              ),
                            ),
                          )
                        else ...[
                          if (pastEvents.isNotEmpty)
                            SliverPadding(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                              sliver: SliverToBoxAdapter(
                                child: _buildCollapsiblePastEventsSection(
                                  theme: theme,
                                  scheme: scheme,
                                  prefs: activePrefs,
                                  pastEvents: pastEvents,
                                  now: now,
                                  uwuOn: uwuOn,
                                ),
                              ),
                            ),
                          if (firstTermEvents.isNotEmpty) ...[
                            SliverPadding(
                              padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
                              sliver: SliverToBoxAdapter(
                                child: _buildSemesterHeader(
                                  theme: theme,
                                  scheme: scheme,
                                  title: 'I. félév',
                                  rangeSubtitle: 'Szept - Jan',
                                  count: firstTermEvents.length,
                                  isCurrent:
                                      termProgress.termLabel == 'I. félév',
                                  uwuOn: uwuOn,
                                ),
                              ),
                            ),
                            SliverPadding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              sliver: SliverList(
                                delegate: SliverChildBuilderDelegate(
                                  (context, index) {
                                    final ev = firstTermEvents[index];
                                    return _buildEventCard(
                                      theme: theme,
                                      scheme: scheme,
                                      prefs: activePrefs,
                                      event: ev,
                                      now: now,
                                      isPast: ev.isPastOn(now),
                                    );
                                  },
                                  childCount: firstTermEvents.length,
                                ),
                              ),
                            ),
                          ],
                          if (secondTermEvents.isNotEmpty) ...[
                            SliverPadding(
                              padding: EdgeInsets.fromLTRB(
                                16,
                                firstTermEvents.isNotEmpty ? 16 : 6,
                                16,
                                8,
                              ),
                              sliver: SliverToBoxAdapter(
                                child: _buildSemesterHeader(
                                  theme: theme,
                                  scheme: scheme,
                                  title: 'II. félév',
                                  rangeSubtitle: 'Jan - Jún',
                                  count: secondTermEvents.length,
                                  isCurrent:
                                      termProgress.termLabel == 'II. félév',
                                  uwuOn: uwuOn,
                                ),
                              ),
                            ),
                            SliverPadding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              sliver: SliverList(
                                delegate: SliverChildBuilderDelegate(
                                  (context, index) {
                                    final ev = secondTermEvents[index];
                                    return _buildEventCard(
                                      theme: theme,
                                      scheme: scheme,
                                      prefs: activePrefs,
                                      event: ev,
                                      now: now,
                                      isPast: ev.isPastOn(now),
                                    );
                                  },
                                  childCount: secondTermEvents.length,
                                ),
                              ),
                            ),
                          ],
                        ],
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 36),
                          sliver: SliverToBoxAdapter(
                            child: _buildBottomSourceCard(
                              theme: theme,
                              scheme: scheme,
                              prefs: activePrefs,
                              schedule: schedule,
                              resolvedPdfUrl: resolvedPdfUrl,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCollapsiblePastEventsSection({
    required ThemeData theme,
    required ColorScheme scheme,
    required UserProfilePrefs prefs,
    required List<SchoolYearEvent> pastEvents,
    required DateTime now,
    required bool uwuOn,
  }) {
    final isDark = theme.brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TactileBounce(
          key: const ValueKey<String>('school-year-past-events-toggle'),
          pressedScale: 0.985,
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() => _pastEventsExpanded = !_pastEventsExpanded);
          },
          child: SoftGlassCard(
            prefs: prefs,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            borderRadius: OledTheme.cardRadius,
            child: Row(
              children: [
                Icon(
                  Icons.history_rounded,
                  size: 17,
                  color: scheme.onSurface.withValues(alpha: 0.56),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    uwuLabel(
                      'Elmúlt események (${pastEvents.length})',
                      enabled: uwuOn,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.1,
                      color: scheme.onSurface.withValues(
                        alpha: isDark ? 0.78 : 0.74,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                AnimatedRotation(
                  turns: _pastEventsExpanded ? 0.5 : 0.0,
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  child: Icon(
                    Icons.expand_more_rounded,
                    size: 20,
                    color: scheme.onSurface.withValues(alpha: 0.58),
                  ),
                ),
              ],
            ),
          ),
        ),
        AnimatedCrossFade(
          firstChild: const SizedBox.shrink(),
          secondChild: Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final ev in pastEvents)
                  _buildEventCard(
                    theme: theme,
                    scheme: scheme,
                    prefs: prefs,
                    event: ev,
                    now: now,
                    isPast: true,
                  ),
              ],
            ),
          ),
          crossFadeState: _pastEventsExpanded
              ? CrossFadeState.showSecond
              : CrossFadeState.showFirst,
          duration: const Duration(milliseconds: 260),
          sizeCurve: Curves.easeOutCubic,
          firstCurve: Curves.easeOutCubic,
          secondCurve: Curves.easeOutCubic,
        ),
      ],
    );
  }

  Widget _buildFilterBar({
    required ThemeData theme,
    required ColorScheme scheme,
    required UserProfilePrefs prefs,
    required List<SchoolYearEventCategory> availableCategories,
    required bool uwuOn,
  }) {
    final isDark = theme.brightness == Brightness.dark;
    if (isIOSPlatform) {
      final selectedIdx = _ScheduleFilter.values.indexOf(_selectedFilter);
      return Row(
        children: [
          Expanded(
            child: LiquidBubbleTabBar(
              height: 44.0,
              fontSize: 12.5,
              padding: EdgeInsets.zero,
              liquidGlassEnabled: true,
              selectedIndex: selectedIdx < 0 ? 0 : selectedIdx,
              items: [
                for (final filter in _ScheduleFilter.values)
                  LiquidBubbleTabItem(
                    key: ValueKey<String>(
                      'school-year-filter-${filter.keySuffix}',
                    ),
                    label: uwuLabel(filter.label, enabled: uwuOn),
                  ),
              ],
              onSelected: (idx) => _selectFilter(_ScheduleFilter.values[idx]),
            ),
          ),
          if (availableCategories.length > 1) ...[
            const SizedBox(width: 8),
            TactileBounce(
              key: const ValueKey<String>('school-year-category-filter-btn'),
              pressedScale: 0.94,
              onTap: () => _openCategoryFilterSheet(availableCategories, prefs),
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: _hiddenCategories.isNotEmpty
                      ? scheme.primary.withValues(alpha: 0.16)
                      : scheme.onSurface.withValues(
                          alpha: isDark ? 0.06 : 0.045,
                        ),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _hiddenCategories.isNotEmpty
                        ? scheme.primary.withValues(alpha: 0.5)
                        : scheme.outlineVariant.withValues(alpha: 0.36),
                  ),
                ),
                child: Icon(
                  Icons.tune_rounded,
                  size: 18,
                  color: _hiddenCategories.isNotEmpty
                      ? scheme.primary
                      : scheme.onSurface.withValues(alpha: 0.72),
                ),
              ),
            ),
          ],
        ],
      );
    }
    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const ClampingScrollPhysics(),
            child: Row(
              children: [
                for (final filter in _ScheduleFilter.values) ...[
                  Builder(
                    builder: (_) {
                      final selected = _selectedFilter == filter;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: TactileBounce(
                          key: ValueKey<String>(
                            'school-year-filter-${filter.keySuffix}',
                          ),
                          pressedScale: 0.96,
                          onTap: () => _selectFilter(filter),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOutCubic,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? scheme.primary.withValues(
                                      alpha: isDark ? 0.22 : 0.14,
                                    )
                                  : scheme.onSurface.withValues(
                                      alpha: isDark ? 0.06 : 0.045,
                                    ),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: selected
                                    ? scheme.primary.withValues(alpha: 0.55)
                                    : scheme.outlineVariant
                                        .withValues(alpha: 0.36),
                                width: selected ? 1.2 : 0.9,
                              ),
                            ),
                            child: Text(
                              uwuLabel(filter.label, enabled: uwuOn),
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: selected
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                color: selected
                                    ? scheme.primary
                                    : scheme.onSurface.withValues(alpha: 0.78),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
        if (availableCategories.length > 1)
          TactileBounce(
            key: const ValueKey<String>('school-year-category-filter-btn'),
            pressedScale: 0.94,
            onTap: () => _openCategoryFilterSheet(availableCategories, prefs),
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: _hiddenCategories.isNotEmpty
                    ? scheme.primary.withValues(alpha: 0.16)
                    : scheme.onSurface.withValues(alpha: isDark ? 0.06 : 0.045),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _hiddenCategories.isNotEmpty
                      ? scheme.primary.withValues(alpha: 0.5)
                      : scheme.outlineVariant.withValues(alpha: 0.36),
                ),
              ),
              child: Icon(
                Icons.tune_rounded,
                size: 17,
                color: _hiddenCategories.isNotEmpty
                    ? scheme.primary
                    : scheme.onSurface.withValues(alpha: 0.72),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildSemesterHeader({
    required ThemeData theme,
    required ColorScheme scheme,
    required String title,
    required String rangeSubtitle,
    required int count,
    required bool isCurrent,
    required bool uwuOn,
  }) {
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isCurrent
                ? scheme.primary
                : scheme.onSurface.withValues(alpha: 0.32),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          uwuLabel(title, enabled: uwuOn),
          style: theme.textTheme.titleSmall?.copyWith(
            fontSize: 14.5,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.2,
          ),
        ),
        const SizedBox(width: 8),
        Text(
          uwuLabel(rangeSubtitle, enabled: uwuOn),
          style: theme.textTheme.labelSmall?.copyWith(
            color: scheme.onSurface.withValues(alpha: 0.52),
            fontWeight: FontWeight.w600,
          ),
        ),
        const Spacer(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: isCurrent
                ? scheme.primary.withValues(alpha: 0.12)
                : scheme.onSurface.withValues(alpha: 0.055),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            uwuLabel('$count esemény', enabled: uwuOn),
            style: theme.textTheme.labelSmall?.copyWith(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: isCurrent
                  ? scheme.primary
                  : scheme.onSurface.withValues(alpha: 0.60),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBottomSourceCard({
    required ThemeData theme,
    required ColorScheme scheme,
    required UserProfilePrefs prefs,
    required SchoolYearSchedule schedule,
    required String? resolvedPdfUrl,
  }) {
    final uwuOn = prefs.uwuModeEnabled;
    final displayUrl = _customUrl ??
        schedule.sourceUrl ??
        schedule.pdfUrl ??
        schedule.icsUrl;
    return RepaintBoundary(
      child: SoftGlassCard(
        key: const ValueKey<String>('school-year-source-card'),
        prefs: prefs,
        padding: const EdgeInsets.all(14),
        borderRadius: OledTheme.cardRadius,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.language_rounded, size: 16, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    uwuLabel('Forrás és Iskolai Honlap', enabled: uwuOn),
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  schedule.sourceLabel,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              displayUrl != null && displayUrl.isNotEmpty
                  ? displayUrl
                  : uwuLabel(
                      'Országos tanév rendje (nem található automatikus iskolai URL)',
                      enabled: uwuOn,
                    ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurface.withValues(alpha: 0.68),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              uwuLabel(
                'Utolsó szinkron: ${_syncFormat.format(schedule.fetchedAt.toLocal())}',
                enabled: uwuOn,
              ),
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 11,
                color: scheme.onSurface.withValues(alpha: 0.55),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                RealGlassActionButton(
                  buttonKey:
                      const ValueKey<String>('school-year-bottom-url-btn'),
                  prefs: prefs,
                  borderRadius: 16,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  onTap: _openCustomUrlDialog,
                  fallback: OutlinedButton.icon(
                    key: const ValueKey<String>('school-year-bottom-url-btn'),
                    onPressed: _openCustomUrlDialog,
                    icon: const Icon(Icons.edit_rounded, size: 15),
                    label: Text(
                      uwuLabel('URL megadása / módosítása', enabled: uwuOn),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.edit_rounded, size: 15, color: scheme.primary),
                      const SizedBox(width: 6),
                      Text(
                        uwuLabel('URL megadása / módosítása', enabled: uwuOn),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
                if (displayUrl != null && displayUrl.isNotEmpty)
                  RealGlassActionButton(
                    prefs: prefs,
                    borderRadius: 16,
                    tintColor: scheme.primary,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    onTap: () => _openExternalUrl(resolvedPdfUrl ?? displayUrl),
                    fallback: FilledButton.tonalIcon(
                      onPressed: () =>
                          _openExternalUrl(resolvedPdfUrl ?? displayUrl),
                      icon: const Icon(Icons.open_in_new_rounded, size: 15),
                      label: Text(
                        uwuLabel('Forrás / PDF megnyitása', enabled: uwuOn),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.open_in_new_rounded,
                          size: 15,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          uwuLabel('Forrás / PDF megnyitása', enabled: uwuOn),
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
    );
  }

  Widget _buildHeroCard({
    required ThemeData theme,
    required ColorScheme scheme,
    required UserProfilePrefs prefs,
    required SchoolYearSchedule schedule,
    required SchoolYearEvent? countdownEvent,
    required _TermProgressSnapshot termProgress,
    required String? resolvedPdfUrl,
    required bool isPinned,
    required DateTime now,
  }) {
    final uwuOn = prefs.uwuModeEnabled;
    final focusEvent = countdownEvent;
    final focusColor = OledTheme.semanticForeground(
      focusEvent?.category.color ?? scheme.primary,
      theme.brightness,
    );
    final termPct = (termProgress.termProgress * 100).round();
    final yearPct = (termProgress.yearProgress * 100).round();

    final bool isOngoing = focusEvent != null && focusEvent.isOngoingOn(now);
    final bool isBreakFocus = focusEvent != null &&
        (focusEvent.category == SchoolYearEventCategory.szunetek ||
            focusEvent.type == SchoolYearEventType.schoolBreak);

    final String eyebrowLabel;
    final String headline;
    final String countdownPill;
    final String subtitle;

    if (focusEvent != null) {
      if (isOngoing) {
        eyebrowLabel =
            isPinned ? 'Kitűzött • Aktuális' : 'Aktuális időszak';
        countdownPill = 'Még ${focusEvent.daysRemaining(now)} nap';
      } else {
        eyebrowLabel = isPinned
            ? 'Kitűzött esemény'
            : (isBreakFocus ? 'Következő szünet' : 'Következő esemény');
        final until = focusEvent.daysUntil(now);
        countdownPill = until == 0 ? 'Ma' : '$until nap múlva';
      }
      headline = focusEvent.title;
      subtitle = _formatRange(focusEvent);
    } else {
      eyebrowLabel = '${schedule.schoolYearLabel}-es tanév';
      headline = termProgress.termLabel;
      countdownPill = '$termPct%';
      subtitle = schedule.schoolName ?? schedule.sourceLabel;
    }

    return RepaintBoundary(
      child: SoftGlassCard(
        key: const ValueKey<String>('school-year-hero-card'),
        prefs: prefs,
        padding: const EdgeInsets.all(18),
        borderRadius: OledTheme.largeRadius,
        border: Border.all(
          color: focusColor.withValues(alpha: 0.42),
          width: 1.1,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: focusColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          focusEvent?.category.icon ??
                              Icons.calendar_today_rounded,
                          size: 13,
                          color: focusColor,
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            uwuLabel(eyebrowLabel, enabled: uwuOn),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: focusColor,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 4.5,
                  ),
                  decoration: BoxDecoration(
                    color: focusColor.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: focusColor.withValues(alpha: 0.32),
                    ),
                  ),
                  child: Text(
                    countdownPill,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w900,
                      color: focusColor,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              uwuLabel(headline, enabled: uwuOn),
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w900,
                letterSpacing: -0.4,
                height: 1.15,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              uwuLabel(subtitle, enabled: uwuOn),
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurface.withValues(alpha: 0.68),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    uwuLabel(
                      '${termProgress.termLabel} haladása',
                      enabled: uwuOn,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurface.withValues(alpha: 0.66),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    '$termPct% • Tanév $yearPct%',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: scheme.primary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: termProgress.termProgress,
                minHeight: 6,
                backgroundColor: scheme.onSurface.withValues(alpha: 0.08),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TactileBounce(
                  key: const ValueKey<String>(
                    'school-year-countdown-target-btn',
                  ),
                  pressedScale: 0.96,
                  onTap: () =>
                      _openCountdownTargetPickerSheet(schedule, now, prefs),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.onSurface.withValues(alpha: 0.055),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: scheme.outlineVariant.withValues(alpha: 0.36),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isPinned
                              ? Icons.push_pin_rounded
                              : Icons.auto_awesome_rounded,
                          size: 13,
                          color: isPinned ? focusColor : scheme.primary,
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            uwuLabel(
                              isPinned
                                  ? 'Kitűzött célpont • Váltás'
                                  : 'Automatikus visszaszámláló',
                              enabled: uwuOn,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurface.withValues(alpha: 0.82),
                            ),
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 15,
                          color: scheme.onSurface.withValues(alpha: 0.62),
                        ),
                      ],
                    ),
                  ),
                ),
                if (resolvedPdfUrl != null && resolvedPdfUrl.isNotEmpty)
                  TactileBounce(
                    key: const ValueKey<String>('school-year-open-pdf-btn'),
                    pressedScale: 0.96,
                    onTap: () => _openExternalUrl(resolvedPdfUrl),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: scheme.primary.withValues(alpha: 0.34),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.picture_as_pdf_rounded,
                            size: 13,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            uwuLabel('Forrás / PDF', enabled: uwuOn),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: scheme.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _formatDetailedRange(SchoolYearEvent event) {
    const weekdays = [
      '',
      'Hétfő',
      'Kedd',
      'Szerda',
      'Csütörtök',
      'Péntek',
      'Szombat',
      'Vasárnap',
    ];
    final s = event.startDate.toLocal();
    final e = event.endDate.toLocal();
    final sDay = weekdays[s.weekday.clamp(1, 7)];
    final eDay = weekdays[e.weekday.clamp(1, 7)];
    if (DateUtils.dateOnly(s) == DateUtils.dateOnly(e)) {
      return '${_dateFormat.format(s)} ($sDay)';
    }
    return '${_dateFormat.format(s)} ($sDay) - ${_dateFormat.format(e)} ($eDay) • ${event.durationDays} nap';
  }

  Future<void> _openEventDetailSheet({
    required SchoolYearEvent event,
    required DateTime now,
    required UserProfilePrefs prefs,
    required bool isPast,
  }) async {
    HapticFeedback.lightImpact();
    final cat = event.category;
    final ongoing = event.isOngoingOn(now);
    final daysUntil = event.daysUntil(now);
    final uwuOn = prefs.uwuModeEnabled;
    final closeMode = prefs.modalCloseMode;

    final String daysRemainingText;
    if (ongoing) {
      daysRemainingText = 'Folyamatban • Még ${event.daysRemaining(now)} nap hátra';
    } else if (isPast) {
      daysRemainingText = 'Elmúlt';
    } else if (daysUntil == 0) {
      daysRemainingText = 'Ma';
    } else {
      daysRemainingText = '$daysUntil nap múlva';
    }

    await showFloatingGlassSheet<void>(
      context: context,
      prefs: prefs,
      barrierColor: resolveSoftBlurBarrierColor(context, prefs: prefs),
      builder: (sheetCtx) {
        var localPinned = _pinnedCountdownEventId == event.id;
        return StatefulBuilder(
          builder: (innerCtx, setSheetState) {
            final theme = Theme.of(innerCtx);
            final scheme = theme.colorScheme;
            final isDark = theme.brightness == Brightness.dark;
            final tint = OledTheme.semanticForeground(cat.color, theme.brightness);

            return ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 520,
                maxHeight: MediaQuery.sizeOf(innerCtx).height * 0.84,
              ),
              child: FrostedBottomSheetSurface(
                key: ValueKey<String>('school-year-event-detail-sheet-${event.id}'),
                prefs: prefs,
                topRadius: 26.0,
                showDragHandle: true,
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                child: SingleChildScrollView(
                  physics: const FloatingSheetScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: tint.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(
                                color: tint.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Icon(cat.icon, color: tint, size: 21),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: tint.withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        uwuLabel(cat.label, enabled: uwuOn),
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: tint,
                                        ),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: scheme.onSurface.withValues(alpha: 0.07),
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        uwuLabel(
                                          event.sourceBadgeLabel,
                                          enabled: uwuOn,
                                        ),
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: scheme.onSurface
                                              .withValues(alpha: 0.72),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  uwuLabel(event.title, enabled: uwuOn),
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: -0.2,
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
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: scheme.onSurface.withValues(
                            alpha: isDark ? 0.05 : 0.035,
                          ),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: scheme.outlineVariant.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.calendar_month_rounded,
                                  size: 16,
                                  color: scheme.primary,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    uwuLabel(
                                      _formatDetailedRange(event),
                                      enabled: uwuOn,
                                    ),
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Icon(
                                  Icons.timelapse_rounded,
                                  size: 16,
                                  color: tint,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    uwuLabel(daysRemainingText, enabled: uwuOn),
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      color: tint,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (event.description != null &&
                                event.description!.trim().isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Divider(
                                height: 1,
                                color: scheme.outlineVariant
                                    .withValues(alpha: 0.3),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                uwuLabel(
                                  event.description!.trim(),
                                  enabled: uwuOn,
                                ),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color:
                                      scheme.onSurface.withValues(alpha: 0.78),
                                  height: 1.38,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      TactileBounce(
                        key: const ValueKey<String>(
                          'school-year-detail-pin-toggle',
                        ),
                        pressedScale: 0.985,
                        onTap: isPast
                            ? null
                            : () async {
                                final nextId = localPinned ? null : event.id;
                                setSheetState(() => localPinned = !localPinned);
                                await _setPinnedCountdownEvent(nextId);
                              },
                        child: Opacity(
                          opacity: isPast ? 0.55 : 1.0,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: localPinned
                                  ? tint.withValues(alpha: isDark ? 0.18 : 0.12)
                                  : scheme.onSurface.withValues(
                                      alpha: isDark ? 0.05 : 0.035,
                                    ),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: localPinned
                                    ? tint.withValues(alpha: 0.65)
                                    : scheme.outlineVariant
                                        .withValues(alpha: 0.35),
                                width: localPinned ? 1.3 : 1.0,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  localPinned
                                      ? Icons.push_pin_rounded
                                      : Icons.push_pin_outlined,
                                  size: 19,
                                  color: localPinned
                                      ? tint
                                      : scheme.onSurface.withValues(alpha: 0.72),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        uwuLabel(
                                          isPast
                                              ? 'Elmúlt esemény nem tűzhető ki'
                                              : (localPinned
                                                  ? 'Kitűzve a visszaszámlálóra'
                                                  : 'Kitűzés visszaszámlálónak'),
                                          enabled: uwuOn,
                                        ),
                                        style: theme.textTheme.labelLarge
                                            ?.copyWith(
                                          fontWeight: FontWeight.w800,
                                          color: localPinned
                                              ? tint
                                              : scheme.onSurface,
                                        ),
                                      ),
                                      if (!isPast)
                                        Text(
                                          uwuLabel(
                                            localPinned
                                                ? 'Koppints a kitűzés feloldásához'
                                                : 'Megjelenítés a fő kártyán és a profilban',
                                            enabled: uwuOn,
                                          ),
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                            color: scheme.onSurface
                                                .withValues(alpha: 0.64),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                if (!isPast)
                                  LiquidGlassToggle(
                                    prefs: widget.prefs,
                                    value: localPinned,
                                    onChanged: (val) async {
                                      final nextId = val ? event.id : null;
                                      setSheetState(() => localPinned = val);
                                      await _setPinnedCountdownEvent(nextId);
                                    },
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (event.isCustom)
                        RealGlassActionButton(
                          buttonKey: const ValueKey<String>(
                            'school-year-delete-event-btn',
                          ),
                          prefs: prefs,
                          expandWidth: true,
                          borderRadius: 14,
                          tintColor: scheme.error,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          onTap: () {
                            Navigator.of(sheetCtx).pop();
                            unawaited(_deleteCustomEvent(event));
                          },
                          fallback: OutlinedButton.icon(
                            key: const ValueKey<String>(
                              'school-year-delete-event-btn',
                            ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: scheme.error,
                              side: BorderSide(
                                color: scheme.error.withValues(alpha: 0.4),
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: () {
                              Navigator.of(sheetCtx).pop();
                              unawaited(_deleteCustomEvent(event));
                            },
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                            ),
                            label: Text(
                              uwuLabel('Saját esemény törlése', enabled: uwuOn),
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.delete_outline_rounded,
                                size: 18,
                                color: scheme.error,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                uwuLabel(
                                  'Saját esemény törlése',
                                  enabled: uwuOn,
                                ),
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: scheme.error,
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        RealGlassActionButton(
                          buttonKey: const ValueKey<String>(
                            'school-year-hide-event-btn',
                          ),
                          prefs: prefs,
                          expandWidth: true,
                          borderRadius: 14,
                          tintColor: scheme.error,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          onTap: () {
                            Navigator.of(sheetCtx).pop();
                            unawaited(_hideBuiltInEvent(event));
                          },
                          fallback: OutlinedButton.icon(
                            key: const ValueKey<String>(
                              'school-year-hide-event-btn',
                            ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: scheme.error,
                              side: BorderSide(
                                color: scheme.error.withValues(alpha: 0.4),
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: () {
                              Navigator.of(sheetCtx).pop();
                              unawaited(_hideBuiltInEvent(event));
                            },
                            icon: const Icon(
                              Icons.visibility_off_outlined,
                              size: 18,
                            ),
                            label: Text(
                              uwuLabel('Elrejtés / Törlés', enabled: uwuOn),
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
                                uwuLabel('Elrejtés / Törlés', enabled: uwuOn),
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: scheme.error,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (closeMode.showBottomButton) ...[
                        const SizedBox(height: 14),
                        PopupBottomCloseButton(
                          onTap: () => Navigator.of(sheetCtx).pop(),
                          uwuEnabled: uwuOn,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildDatePill({
    required ThemeData theme,
    required ColorScheme scheme,
    required SchoolYearEvent event,
    required Color tint,
    required bool isPast,
    required bool ongoing,
  }) {
    final s = event.startDate.toLocal();
    final e = event.endDate.toLocal();
    final sameDay = DateUtils.dateOnly(s) == DateUtils.dateOnly(e);
    final sameMonth = s.month == e.month;
    final badgeFg = isPast
        ? scheme.onSurface.withValues(alpha: 0.62)
        : tint;
    final badgeBg = isPast
        ? scheme.onSurface.withValues(alpha: 0.06)
        : tint.withValues(alpha: ongoing ? 0.20 : 0.12);
    final badgeBorder = isPast
        ? scheme.outlineVariant.withValues(alpha: 0.28)
        : tint.withValues(alpha: ongoing ? 0.48 : 0.26);

    final Widget dateContent;
    if (sameDay) {
      dateContent = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _monthAbbr(s),
            maxLines: 1,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
              color: badgeFg.withValues(alpha: 0.85),
            ),
          ),
          Text(
            '${s.day}',
            maxLines: 1,
            style: TextStyle(
              fontSize: 16.5,
              fontWeight: FontWeight.w900,
              height: 1.05,
              color: badgeFg,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      );
    } else if (sameMonth) {
      dateContent = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _monthAbbr(s),
            maxLines: 1,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
              color: badgeFg.withValues(alpha: 0.85),
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '${s.day}-${e.day}',
              maxLines: 1,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w900,
                height: 1.1,
                color: badgeFg,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      );
    } else {
      dateContent = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '${_monthAbbr(s)} ${s.day}',
              maxLines: 1,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w900,
                height: 1.15,
                color: badgeFg,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '- ${_monthAbbr(e)} ${e.day}',
              maxLines: 1,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                height: 1.15,
                color: badgeFg.withValues(alpha: 0.85),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      );
    }

    return Semantics(
      label: _formatDatePillSemantics(event),
      child: Container(
        width: 74,
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: badgeBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: badgeBorder, width: 0.9),
        ),
        child: dateContent,
      ),
    );
  }

  String _buildEventSubtitle(SchoolYearEvent event) {
    final days = event.durationDays;
    final cleanDesc = (event.description ?? '').trim();
    if (event.effectiveSource == SchoolYearEventSource.school) {
      return days > 1 ? 'Iskolai program • $days nap' : 'Iskolai program';
    }
    if (event.isCustom) {
      return days > 1 ? 'Saját esemény • $days nap' : 'Saját esemény';
    }
    if (days > 1) {
      return '${event.category.shortLabel} • $days nap';
    }
    if (cleanDesc.isNotEmpty &&
        cleanDesc.length <= 48 &&
        cleanDesc.toLowerCase() != event.title.trim().toLowerCase()) {
      return cleanDesc;
    }
    return event.category.label;
  }

  Widget _buildEventCard({
    required ThemeData theme,
    required ColorScheme scheme,
    required UserProfilePrefs prefs,
    required SchoolYearEvent event,
    required DateTime now,
    required bool isPast,
  }) {
    final uwuOn = prefs.uwuModeEnabled;
    final cat = event.category;
    final tint = OledTheme.semanticForeground(cat.color, theme.brightness);
    final ongoing = event.isOngoingOn(now);
    final daysUntil = event.daysUntil(now);
    final isPinned = _pinnedCountdownEventId == event.id;
    final subtitleText = _buildEventSubtitle(event);

    final Widget statusBadge;
    if (ongoing) {
      statusBadge = Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(
              color: tint.withValues(alpha: 0.20),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: tint.withValues(alpha: 0.55)),
            ),
            child: Text(
              uwuLabel('Aktuális', enabled: uwuOn),
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w900,
                color: tint,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'még ${event.daysRemaining(now)} nap',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: tint.withValues(alpha: 0.88),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      );
    } else if (isPast) {
      statusBadge = Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(
          color: scheme.onSurface.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          uwuLabel('Elmúlt', enabled: uwuOn),
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: scheme.onSurface.withValues(alpha: 0.55),
          ),
        ),
      );
    } else {
      statusBadge = Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2.5),
            decoration: BoxDecoration(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: tint.withValues(alpha: 0.45),
                width: 1.0,
              ),
            ),
            child: Text(
              uwuLabel('Közelgő', enabled: uwuOn),
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: tint,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            daysUntil == 0 ? 'Ma' : '$daysUntil nap',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface.withValues(alpha: 0.58),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      );
    }

    return RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Opacity(
          opacity: isPast ? 0.52 : 1.0,
          child: TactileBounce(
            key: ValueKey<String>('school-year-event-card-${event.id}'),
            pressedScale: 0.985,
            onTap: () => _openEventDetailSheet(
              event: event,
              now: now,
              prefs: prefs,
              isPast: isPast,
            ),
            child: SoftGlassCard(
              prefs: prefs,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: (ongoing || isPinned)
                    ? tint.withValues(alpha: 0.68)
                    : theme.dividerColor,
                width: (ongoing || isPinned) ? 1.3 : 0.9,
              ),
              child: Row(
                children: [
                  _buildDatePill(
                    theme: theme,
                    scheme: scheme,
                    event: event,
                    tint: tint,
                    isPast: isPast,
                    ongoing: ongoing,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                uwuLabel(event.title, enabled: uwuOn),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            if (isPinned) ...[
                              const SizedBox(width: 4),
                              Icon(
                                Icons.push_pin_rounded,
                                size: 13,
                                color: tint,
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          uwuLabel(subtitleText, enabled: uwuOn),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 11.5,
                            color: scheme.onSurface.withValues(alpha: 0.64),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  statusBadge,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CustomUrlSheetContent extends StatefulWidget {
  final String initialUrl;
  final bool hasOverride;
  final UserProfilePrefs prefs;

  const _CustomUrlSheetContent({
    required this.initialUrl,
    required this.hasOverride,
    required this.prefs,
  });

  @override
  State<_CustomUrlSheetContent> createState() => _CustomUrlSheetContentState();
}

class _CustomUrlSheetContentState extends State<_CustomUrlSheetContent> {
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.initialUrl);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final closeMode = widget.prefs.modalCloseMode;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520),
      child: FrostedBottomSheetSurface(
        topRadius: 26,
        prefs: widget.prefs,
        showDragHandle: true,
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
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
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Icon(
                        Icons.link_rounded,
                        size: 19,
                        color: scheme.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        uwu('Iskolai honlap URL'),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    if (closeMode.showTopX)
                      PopupTopCloseButton(
                        onTap: () => Navigator.of(context).pop(null),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  uwu(
                    'Illeszd be az iskola weboldalának, .ics naptárának vagy közvetlenül a Tanév rendje oldalának / PDF-jének linkjét:',
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurface.withValues(alpha: 0.72),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey<String>('school-year-custom-url-input'),
                  controller: _ctrl,
                  scrollPadding: const EdgeInsets.only(bottom: 96.0),
                  autofocus: true,
                  keyboardType: TextInputType.url,
                  decoration: InputDecoration(
                    hintText: 'https://iskola.hu/tanev-rendje',
                    prefixIcon: const Icon(Icons.language_rounded),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (widget.hasOverride)
                      RealGlassActionButton(
                        prefs: widget.prefs,
                        borderRadius: 999,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        onTap: () => Navigator.of(context).pop(''),
                        fallback: TextButton(
                          onPressed: () => Navigator.of(context).pop(''),
                          child: Text(uwu('Alapértelmezett')),
                        ),
                        child: Text(
                          uwu('Alapértelmezett'),
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                      ),
                    RealGlassActionButton(
                      prefs: widget.prefs,
                      borderRadius: 999,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      onTap: () => Navigator.of(context).pop(null),
                      fallback: TextButton(
                        onPressed: () => Navigator.of(context).pop(null),
                        child: Text(uwu('Mégse')),
                      ),
                      child: Text(
                        uwu('Mégse'),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    RealGlassActionButton(
                      buttonKey:
                          const ValueKey<String>('school-year-save-url-btn'),
                      prefs: widget.prefs,
                      borderRadius: 999,
                      tintColor: Theme.of(context).colorScheme.primary,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 9,
                      ),
                      onTap: () =>
                          Navigator.of(context).pop(_ctrl.text.trim()),
                      fallback: FilledButton(
                        key: const ValueKey<String>('school-year-save-url-btn'),
                        onPressed: () =>
                            Navigator.of(context).pop(_ctrl.text.trim()),
                        child: Text(uwu('Mentés')),
                      ),
                      child: Text(
                        uwu('Mentés'),
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
                if (closeMode.showBottomButton) ...[
                  const SizedBox(height: 12),
                  PopupBottomCloseButton(
                    onTap: () => Navigator.of(context).pop(null),
                    uwuEnabled: widget.prefs.uwuModeEnabled,
                  ),
                ],
              ],
            ),
          ),
        ),
    );
  }
}

class _CustomEventSheetContent extends StatefulWidget {
  final DateTime initialStartDate;
  final DateFormat shortFormat;
  final UserProfilePrefs prefs;

  const _CustomEventSheetContent({
    required this.initialStartDate,
    required this.shortFormat,
    required this.prefs,
  });

  @override
  State<_CustomEventSheetContent> createState() =>
      _CustomEventSheetContentState();
}

class _CustomEventSheetContentState extends State<_CustomEventSheetContent> {
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _descCtrl = TextEditingController();
  SchoolYearEventType _selectedType = SchoolYearEventType.specialDay;
  late DateTime _startDate = widget.initialStartDate;
  late DateTime _endDate = widget.initialStartDate;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final closeMode = widget.prefs.modalCloseMode;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520),
      child: FrostedBottomSheetSurface(
        topRadius: 26,
        prefs: widget.prefs,
        showDragHandle: true,
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          physics: const FloatingSheetScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        uwu('Saját esemény hozzáadása'),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    if (closeMode.showTopX)
                      PopupTopCloseButton(
                        onTap: () => Navigator.of(context).pop(),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _titleCtrl,
                  scrollPadding: const EdgeInsets.only(bottom: 96.0),
                  decoration: InputDecoration(
                    labelText: uwu('Megnevezés (pl. Diáknap)'),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<SchoolYearEventType>(
                  initialValue: _selectedType,
                  decoration: InputDecoration(
                    labelText: uwu('Típus'),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  items: SchoolYearEventType.values
                      .map(
                        (t) => DropdownMenuItem(
                          value: t,
                          child: Text(t.label),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setState(() => _selectedType = v);
                    }
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: RealGlassActionButton(
                        prefs: widget.prefs,
                        expandWidth: true,
                        borderRadius: 14,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 11,
                        ),
                        onTap: () async {
                          final picked = await showTintaDatePickerSheet(
                            context: context,
                            prefs: widget.prefs,
                            initialDate: _startDate,
                            firstDate: DateTime(2024),
                            lastDate: DateTime(2032),
                          );
                          if (picked != null && mounted) {
                            setState(() {
                              _startDate = picked;
                              if (_endDate.isBefore(_startDate)) {
                                _endDate = _startDate;
                              }
                            });
                          }
                        },
                        fallback: OutlinedButton(
                          onPressed: () async {
                            final picked = await showTintaDatePickerSheet(
                              context: context,
                              prefs: widget.prefs,
                              initialDate: _startDate,
                              firstDate: DateTime(2024),
                              lastDate: DateTime(2032),
                            );
                            if (picked != null && mounted) {
                              setState(() {
                                _startDate = picked;
                                if (_endDate.isBefore(_startDate)) {
                                  _endDate = _startDate;
                                }
                              });
                            }
                          },
                          child: Text(
                            'Kezdet: ${widget.shortFormat.format(_startDate)}',
                          ),
                        ),
                        child: Center(
                          child: Text(
                            'Kezdet: ${widget.shortFormat.format(_startDate)}',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: RealGlassActionButton(
                        prefs: widget.prefs,
                        expandWidth: true,
                        borderRadius: 14,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 11,
                        ),
                        onTap: () async {
                          final picked = await showTintaDatePickerSheet(
                            context: context,
                            prefs: widget.prefs,
                            initialDate: _endDate,
                            firstDate: _startDate,
                            lastDate: DateTime(2032),
                          );
                          if (picked != null && mounted) {
                            setState(() => _endDate = picked);
                          }
                        },
                        fallback: OutlinedButton(
                          onPressed: () async {
                            final picked = await showTintaDatePickerSheet(
                              context: context,
                              prefs: widget.prefs,
                              initialDate: _endDate,
                              firstDate: _startDate,
                              lastDate: DateTime(2032),
                            );
                            if (picked != null && mounted) {
                              setState(() => _endDate = picked);
                            }
                          },
                          child: Text(
                            'Vége: ${widget.shortFormat.format(_endDate)}',
                          ),
                        ),
                        child: Center(
                          child: Text(
                            'Vége: ${widget.shortFormat.format(_endDate)}',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _descCtrl,
                  scrollPadding: const EdgeInsets.only(bottom: 96.0),
                  decoration: InputDecoration(
                    labelText: uwu('Megjegyzés (opcionális)'),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    RealGlassActionButton(
                      prefs: widget.prefs,
                      borderRadius: 999,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      onTap: () => Navigator.of(context).pop(),
                      fallback: TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: Text(uwu('Mégse')),
                      ),
                      child: Text(
                        uwu('Mégse'),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    RealGlassActionButton(
                      prefs: widget.prefs,
                      borderRadius: 999,
                      tintColor: Theme.of(context).colorScheme.primary,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 9,
                      ),
                      onTap: () {
                        final title = _titleCtrl.text.trim();
                        if (title.isEmpty) return;
                        Navigator.of(context).pop(
                          SchoolYearEvent(
                            id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
                            title: title,
                            startDate: _startDate,
                            endDate: _endDate,
                            type: _selectedType,
                            description: _descCtrl.text.trim().isEmpty
                                ? null
                                : _descCtrl.text.trim(),
                            isCustom: true,
                            source: SchoolYearEventSource.custom,
                          ),
                        );
                      },
                      fallback: FilledButton(
                        onPressed: () {
                          final title = _titleCtrl.text.trim();
                          if (title.isEmpty) return;
                          Navigator.of(context).pop(
                            SchoolYearEvent(
                              id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
                              title: title,
                              startDate: _startDate,
                              endDate: _endDate,
                              type: _selectedType,
                              description: _descCtrl.text.trim().isEmpty
                                  ? null
                                  : _descCtrl.text.trim(),
                              isCustom: true,
                              source: SchoolYearEventSource.custom,
                            ),
                          );
                        },
                        child: Text(uwu('Hozzáadás')),
                      ),
                      child: Text(
                        uwu('Hozzáadás'),
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
                if (closeMode.showBottomButton) ...[
                  const SizedBox(height: 12),
                  PopupBottomCloseButton(
                    onTap: () => Navigator.of(context).pop(),
                    uwuEnabled: widget.prefs.uwuModeEnabled,
                  ),
                ],
              ],
            ),
          ),
        ),
    );
  }
}
