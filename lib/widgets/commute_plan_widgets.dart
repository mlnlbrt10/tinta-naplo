import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../services/commute_plan_service.dart';
import '../services/menetrend_service.dart';
import '../services/token_storage_service.dart';
import '../theme/oled_theme.dart';
import '../utils/uwu_helper.dart';
import 'animation_helpers.dart';
import 'frosted_inspection_modal.dart';
import 'tinta_toast.dart';

const Color _kCommuteOledSurface = Color(0xFF141816);
const Color _kCommuteOledBorder = Color(0xFF222825);
const List<String> _kWeekdayLabels = [
  'Hétfő',
  'Kedd',
  'Szerda',
  'Csütörtök',
  'Péntek',
  'Szombat',
  'Vasárnap',
];
const List<String> _kWeekdayShortLabels = [
  'H',
  'K',
  'Sze',
  'Cs',
  'P',
  'Szo',
  'V',
];

IconData commuteModeIcon(CommuteTransitMode mode) {
  return switch (mode) {
    CommuteTransitMode.bus => Icons.directions_bus_rounded,
    CommuteTransitMode.train => Icons.train_rounded,
    CommuteTransitMode.local => Icons.tram_rounded,
  };
}

Color commuteModeAccent(CommuteTransitMode mode, ColorScheme scheme) {
  return switch (mode) {
    CommuteTransitMode.bus => scheme.primary,
    CommuteTransitMode.train => const Color(0xFF38BDF8),
    CommuteTransitMode.local => const Color(0xFFF59E0B),
  };
}

/// Compact OLED commute card displayed inside Timetable daily views before the
/// first class (`Reggeli indulás`) and after the last active class (`Hazautazás`).
class TimetableCommuteLegCard extends StatelessWidget {
  final CommuteTransitLeg leg;
  final String fallbackBoardingStop;
  final bool isDateOverride;
  final VoidCallback onTap;
  final VoidCallback? onBPlanTap;

  const TimetableCommuteLegCard({
    super.key,
    required this.leg,
    this.fallbackBoardingStop = '',
    this.isDateOverride = false,
    required this.onTap,
    this.onBPlanTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final accent = commuteModeAccent(leg.mode, scheme);
    final resolvedAccent = OledTheme.semanticForeground(accent, theme.brightness);
    final cardSurface = isDark
        ? _kCommuteOledSurface
        : scheme.surfaceContainerLow;
    final cardBorder = isDark
        ? _kCommuteOledBorder
        : scheme.outlineVariant.withValues(alpha: 0.45);
    final effectiveBoarding = leg.boardingStop.trim().isNotEmpty
        ? leg.boardingStop.trim()
        : fallbackBoardingStop.trim();
    final dest = leg.destinationStop.trim();
    final routeStops = [
      if (effectiveBoarding.isNotEmpty) effectiveBoarding,
      if (dest.isNotEmpty) dest,
    ].join(' • ');
    final timeMeta = leg.arrivalTime != null && leg.arrivalTime!.isNotEmpty
        ? '${leg.departureTime} - ${leg.arrivalTime}'
        : leg.departureTime;

    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: TactileBounce(
        pressedScale: 0.98,
        onTap: onTap,
        child: Container(
          key: ValueKey<String>('timetable-commute-card-${leg.id}'),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: cardSurface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: cardBorder, width: 1.0),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: resolvedAccent.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: resolvedAccent.withValues(alpha: 0.35),
                    width: 1.0,
                  ),
                ),
                child: Icon(
                  commuteModeIcon(leg.mode),
                  size: 20,
                  color: resolvedAccent,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: resolvedAccent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            'Utazás • ${leg.displayDirectionLabel}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: resolvedAccent,
                            ),
                          ),
                        ),
                        if (isDateOverride) ...[
                          const SizedBox(width: 6),
                          Text(
                            'Egyedi nap',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: scheme.primary,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Text(
                          timeMeta,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: scheme.onSurface,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        if (leg.line.trim().isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              '${leg.mode.label} ${leg.line.trim()}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: scheme.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (routeStops.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        routeStops,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 12,
                          color: scheme.onSurface.withValues(alpha: 0.65),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (leg.feederLegs.isNotEmpty || leg.alternatives.isNotEmpty) ...[
                const SizedBox(width: 8),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (leg.feederLegs.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.onSurface.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '+${leg.feederLegs.length} átszállás',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface.withValues(alpha: 0.78),
                          ),
                        ),
                      ),
                    if (leg.alternatives.isNotEmpty) ...[
                      if (leg.feederLegs.isNotEmpty) const SizedBox(height: 4),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: onBPlanTap ?? onTap,
                        child: Container(
                          key: ValueKey<String>(
                            'timetable-commute-bplan-pill-${leg.id}',
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF59E0B)
                                .withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: const Color(0xFFF59E0B)
                                  .withValues(alpha: 0.42),
                              width: 1.0,
                            ),
                          ),
                          child: const Text(
                            'B-terv',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFFF59E0B),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens the detached floating OLED detail/B-plan modal for a commute leg and day.
Future<void> showCommuteLegDetailModal(
  BuildContext context, {
  required String accountKey,
  required DateTime day,
  required CommuteTransitLeg activeLeg,
  required ResolvedDayCommute resolvedDay,
  UserProfilePrefs? prefs,
}) {
  HapticFeedback.lightImpact();
  final dateStr = DateFormat('yyyy. MM. dd.').format(day.toLocal());
  final dayLabel = _kWeekdayLabels[(day.weekday - 1).clamp(0, 6)];

  return showFloatingGlassSheet<void>(
    context: context,
    prefs: prefs,
    useRootNavigator: true,
    builder: (sheetCtx) {
      final theme = Theme.of(sheetCtx);
      final scheme = theme.colorScheme;
      final isDark = theme.brightness == Brightness.dark;
      final cardBg = isDark ? _kCommuteOledSurface : scheme.surfaceContainerLow;
      final cardBorder = isDark
          ? _kCommuteOledBorder
          : scheme.outlineVariant.withValues(alpha: 0.42);
      final legs = resolvedDay.schedule.sortedLegs;
      final effectiveDefaultStop =
          resolvedDay.schedule.defaultBoardingStop.trim();

      return FrostedBottomSheetSurface(
        prefs: prefs,
        showDragHandle: true,
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
        child: SingleChildScrollView(
          physics: const FloatingSheetScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: commuteModeAccent(activeLeg.mode, scheme)
                          .withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: commuteModeAccent(activeLeg.mode, scheme)
                            .withValues(alpha: 0.40),
                      ),
                    ),
                    child: Icon(
                      commuteModeIcon(activeLeg.mode),
                      size: 20,
                      color: commuteModeAccent(activeLeg.mode, scheme),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          uwuLabel('Utazási terv • $dayLabel'),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          resolvedDay.isDateOverride
                              ? '$dateStr • Adott napi terv'
                              : '$dateStr • Heti ismétlődő terv',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurface.withValues(alpha: 0.65),
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupTopCloseButton(
                    onTap: () => Navigator.of(sheetCtx).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              for (final leg in legs) ...[
                _CommuteDetailLegBlock(
                  leg: leg,
                  isHighlighted: leg.id == activeLeg.id,
                  fallbackBoardingStop: effectiveDefaultStop,
                  cardBg: cardBg,
                  cardBorder: cardBorder,
                ),
                const SizedBox(height: 12),
              ],
              const SizedBox(height: 4),
              FilledButton.icon(
                key: const ValueKey<String>('commute-detail-edit-btn'),
                onPressed: () {
                  Navigator.of(sheetCtx).pop();
                  showCommutePlanEditorModal(
                    context,
                    accountKey: accountKey,
                    initialDate: day,
                    prefs: prefs,
                  );
                },
                icon: const Icon(Icons.edit_rounded, size: 18),
                label: Text(uwu('Editálás')),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _CommuteDetailLegBlock extends StatelessWidget {
  final CommuteTransitLeg leg;
  final bool isHighlighted;
  final String fallbackBoardingStop;
  final Color cardBg;
  final Color cardBorder;

  const _CommuteDetailLegBlock({
    required this.leg,
    required this.isHighlighted,
    required this.fallbackBoardingStop,
    required this.cardBg,
    required this.cardBorder,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = commuteModeAccent(leg.mode, scheme);
    final boarding = leg.boardingStop.trim().isNotEmpty
        ? leg.boardingStop.trim()
        : fallbackBoardingStop;
    final dest = leg.destinationStop.trim();
    final timeStr = leg.arrivalTime != null && leg.arrivalTime!.isNotEmpty
        ? '${leg.departureTime} - ${leg.arrivalTime}'
        : leg.departureTime;

    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isHighlighted ? accent.withValues(alpha: 0.55) : cardBorder,
          width: isHighlighted ? 1.3 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                child: Icon(commuteModeIcon(leg.mode), size: 20, color: accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${leg.displayDirectionLabel} • ${leg.mode.label} ${leg.line}'.trim(),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      timeStr,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: accent,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (boarding.isNotEmpty || dest.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              [
                if (boarding.isNotEmpty) 'Felszállás: $boarding',
                if (dest.isNotEmpty) 'Leszállás: $dest',
              ].join('\n'),
              style: theme.textTheme.bodySmall?.copyWith(
                height: 1.45,
                color: scheme.onSurface.withValues(alpha: 0.78),
              ),
            ),
          ],
          if (leg.feederLegs.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Helyi járatok / átszállás',
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w800,
                color: scheme.onSurface.withValues(alpha: 0.84),
              ),
            ),
            const SizedBox(height: 6),
            for (final f in leg.feederLegs)
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: const Color(0xFF38BDF8).withValues(alpha: 0.16),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        commuteModeIcon(f.mode),
                        size: 15,
                        color: const Color(0xFF38BDF8),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${f.departureTime} • ${f.mode.label} ${f.line} (${f.fromStop} -> ${f.toStop})',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurface.withValues(alpha: 0.8),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          if (leg.alternatives.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text(
              'Alternatív járatok / B-tervek',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: Color(0xFFF59E0B),
              ),
            ),
            const SizedBox(height: 6),
            for (final alt in leg.alternatives)
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.16),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.alt_route_rounded,
                        size: 15,
                        color: Color(0xFFF59E0B),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        [
                          if (alt.departureTime.isNotEmpty) alt.departureTime,
                          if (alt.line.isNotEmpty) alt.line,
                          if (alt.stop.isNotEmpty) alt.stop,
                          if (alt.note.isNotEmpty) alt.note,
                        ].join(' • '),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurface.withValues(alpha: 0.84),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// Opens the OLED modal editor for configuring per-weekday schedules,
/// specific-date overrides, multi-leg transit routes, feeder transfers,
/// and backup B-plan departures.
Future<void> showCommutePlanEditorModal(
  BuildContext context, {
  required String accountKey,
  required DateTime initialDate,
  UserProfilePrefs? prefs,
}) async {
  HapticFeedback.selectionClick();
  await CommutePlanService.instance.load(accountKey);
  if (!context.mounted) return;
  await showFloatingGlassSheet<void>(
    context: context,
    prefs: prefs,
    useRootNavigator: true,
    builder: (_) => _CommutePlanEditorSheet(
      accountKey: accountKey,
      initialDate: initialDate,
      prefs: prefs,
    ),
  );
}

class _CommutePlanEditorSheet extends StatefulWidget {
  final String accountKey;
  final DateTime initialDate;
  final UserProfilePrefs? prefs;

  const _CommutePlanEditorSheet({
    required this.accountKey,
    required this.initialDate,
    this.prefs,
  });

  @override
  State<_CommutePlanEditorSheet> createState() =>
      _CommutePlanEditorSheetState();
}

class _MenetrendAutocompleteField<T> extends StatefulWidget {
  final Key? fieldKey;
  final TextEditingController controller;
  final String labelText;
  final String? hintText;
  final IconData prefixIcon;
  final int minQueryLength;
  final Future<List<T>> Function(String query) onSearch;
  final String Function(T item) itemTitle;
  final String? Function(T item)? itemSubtitle;
  final IconData Function(T item)? itemIcon;
  final String Function(T item) itemValue;
  final ValueChanged<T>? onSelected;
  final ValueChanged<String>? onChanged;
  final bool useOutlineBorder;

  const _MenetrendAutocompleteField({
    this.fieldKey,
    required this.controller,
    required this.labelText,
    this.hintText,
    required this.prefixIcon,
    this.minQueryLength = 2,
    required this.onSearch,
    required this.itemTitle,
    this.itemSubtitle,
    this.itemIcon,
    required this.itemValue,
    this.onSelected,
    this.onChanged,
    this.useOutlineBorder = true,
  });

  @override
  State<_MenetrendAutocompleteField<T>> createState() =>
      _MenetrendAutocompleteFieldState<T>();
}

class _MenetrendAutocompleteFieldState<T>
    extends State<_MenetrendAutocompleteField<T>> {
  Timer? _debounce;
  List<T> _suggestions = const [];
  bool _searching = false;
  bool _showSuggestions = false;
  int _searchEpoch = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _onTextChanged(String raw) {
    widget.onChanged?.call(raw);
    _debounce?.cancel();
    final q = raw.trim();
    if (q.length < widget.minQueryLength) {
      if (_suggestions.isNotEmpty || _searching || _showSuggestions) {
        setState(() {
          _suggestions = const [];
          _searching = false;
          _showSuggestions = false;
        });
      }
      return;
    }
    final epoch = ++_searchEpoch;
    _debounce = Timer(const Duration(milliseconds: 360), () async {
      if (!mounted || epoch != _searchEpoch) return;
      setState(() {
        _searching = true;
      });
      try {
        final results = await widget.onSearch(q);
        if (!mounted || epoch != _searchEpoch) return;
        setState(() {
          _suggestions = results.take(5).toList(growable: false);
          _searching = false;
          _showSuggestions = _suggestions.isNotEmpty;
        });
      } catch (_) {
        if (!mounted || epoch != _searchEpoch) return;
        setState(() {
          _suggestions = const [];
          _searching = false;
          _showSuggestions = false;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final border = widget.useOutlineBorder
        ? OutlineInputBorder(borderRadius: BorderRadius.circular(14))
        : null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: widget.fieldKey,
          controller: widget.controller,
          scrollPadding: const EdgeInsets.only(bottom: 96.0),
          onChanged: _onTextChanged,
          decoration: InputDecoration(
            labelText: widget.labelText,
            hintText: widget.hintText,
            isDense: true,
            prefixIcon: Icon(widget.prefixIcon, size: 18),
            border: border,
            suffixIcon: _searching
                ? const Padding(
                    padding: EdgeInsets.all(11),
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : (widget.controller.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded, size: 18),
                        onPressed: () {
                          _debounce?.cancel();
                          _searchEpoch++;
                          widget.controller.clear();
                          widget.onChanged?.call('');
                          setState(() {
                            _suggestions = const [];
                            _searching = false;
                            _showSuggestions = false;
                          });
                        },
                      )
                    : null),
          ),
        ),
        if (_showSuggestions && _suggestions.isNotEmpty) ...[
          const SizedBox(height: 6),
          Container(
            decoration: BoxDecoration(
              color: isDark
                  ? const Color(0xFF1A201D)
                  : scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isDark
                    ? _kCommuteOledBorder
                    : scheme.outlineVariant.withValues(alpha: 0.45),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (int i = 0; i < _suggestions.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      color: scheme.onSurface.withValues(alpha: 0.08),
                    ),
                  InkWell(
                    borderRadius: BorderRadius.vertical(
                      top: i == 0 ? const Radius.circular(14) : Radius.zero,
                      bottom: i == _suggestions.length - 1
                          ? const Radius.circular(14)
                          : Radius.zero,
                    ),
                    onTap: () {
                      final item = _suggestions[i];
                      final pickedText = widget.itemValue(item);
                      widget.controller.text = pickedText;
                      widget.controller.selection = TextSelection.collapsed(
                        offset: pickedText.length,
                      );
                      widget.onSelected?.call(item);
                      widget.onChanged?.call(pickedText);
                      setState(() {
                        _showSuggestions = false;
                        _suggestions = const [];
                      });
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            widget.itemIcon?.call(_suggestions[i]) ??
                                widget.prefixIcon,
                            size: 16,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  widget.itemTitle(_suggestions[i]),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (widget.itemSubtitle?.call(
                                      _suggestions[i],
                                    ) !=
                                    null)
                                  Text(
                                    widget.itemSubtitle!(_suggestions[i])!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: scheme.onSurface
                                          .withValues(alpha: 0.62),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.north_west_rounded,
                            size: 14,
                            color: scheme.onSurface.withValues(alpha: 0.42),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _CommutePlanEditorSheetState extends State<_CommutePlanEditorSheet> {
  final MenetrendService _menetrendService = MenetrendService();
  late int _selectedWeekday;
  late DateTime _selectedDate;
  bool _editDateOverride = false;
  late final TextEditingController _defaultStopCtrl = TextEditingController();

  CommutePlanConfig get _config =>
      CommutePlanService.instance.getCached(widget.accountKey);

  DailyCommuteSchedule get _activeSchedule {
    if (_editDateOverride) {
      return _config.dateOverrides[CommutePlanConfig.dateKey(_selectedDate)] ??
          _config.weekdaySchedules[_selectedWeekday] ??
          const DailyCommuteSchedule();
    }
    return _config.weekdaySchedules[_selectedWeekday] ??
        const DailyCommuteSchedule();
  }

  @override
  void initState() {
    super.initState();
    _selectedDate = widget.initialDate.toLocal();
    _selectedWeekday = _selectedDate.weekday.clamp(1, 7);
    _editDateOverride = _config.dateOverrides
        .containsKey(CommutePlanConfig.dateKey(_selectedDate));
    _syncDefaultStopField();
  }

  @override
  void dispose() {
    _defaultStopCtrl.dispose();
    super.dispose();
  }

  void _syncDefaultStopField() {
    final text = _activeSchedule.defaultBoardingStop;
    if (_defaultStopCtrl.text != text) {
      _defaultStopCtrl.text = text;
    }
  }

  Future<void> _saveActiveSchedule(DailyCommuteSchedule next) async {
    if (_editDateOverride) {
      await CommutePlanService.instance.saveDateOverride(
        widget.accountKey,
        _selectedDate,
        next,
      );
    } else {
      await CommutePlanService.instance.saveWeekdaySchedule(
        widget.accountKey,
        _selectedWeekday,
        next,
      );
    }
    if (mounted) setState(() {});
  }

  Future<void> _openLegEditor([CommuteTransitLeg? existing]) async {
    final edited = await showFloatingGlassSheet<CommuteTransitLeg>(
      context: context,
      prefs: widget.prefs,
      useRootNavigator: true,
      builder: (_) => _CommuteLegEditorModal(
        prefs: widget.prefs,
        menetrendService: _menetrendService,
        initialLeg: existing ??
            CommuteTransitLeg(
              id: 'leg_${DateTime.now().microsecondsSinceEpoch}',
              direction: CommuteLegDirection.outboundMorning,
              mode: CommuteTransitMode.bus,
              line: '',
              boardingStop: _activeSchedule.defaultBoardingStop,
              destinationStop: '',
              departureTime: '07:15',
            ),
      ),
    );
    if (edited == null) return;
    final current = _activeSchedule;
    final nextLegs = List<CommuteTransitLeg>.from(current.legs);
    final idx = nextLegs.indexWhere((l) => l.id == edited.id);
    if (idx >= 0) {
      nextLegs[idx] = edited;
    } else {
      nextLegs.add(edited);
    }
    await _saveActiveSchedule(current.copyWith(legs: nextLegs));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final cardBg = isDark ? _kCommuteOledSurface : scheme.surfaceContainerLow;
    final cardBorder = isDark
        ? _kCommuteOledBorder
        : scheme.outlineVariant.withValues(alpha: 0.42);
    final schedule = _activeSchedule;
    final legs = schedule.sortedLegs;
    final dateFmt = DateFormat('yyyy. MM. dd.');

    return FrostedBottomSheetSurface(
      prefs: widget.prefs,
      showDragHandle: true,
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 22),
      child: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: const FloatingSheetScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: scheme.primary.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Icon(
                      Icons.commute_rounded,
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
                          uwu('Utazási terv beállítása'),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Napi megállók, járatok, átszállások és B-tervek',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurface.withValues(alpha: 0.64),
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupTopCloseButton(
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              // Weekday chips (H..V)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: List.generate(7, (idx) {
                    final wd = idx + 1;
                    final selected = !_editDateOverride && _selectedWeekday == wd;
                    final hasPlan =
                        (_config.weekdaySchedules[wd]?.legs.isNotEmpty ?? false);
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        key: ValueKey<String>('commute-editor-day-$wd'),
                        label: Text(
                          hasPlan
                              ? '${_kWeekdayShortLabels[idx]} •'
                              : _kWeekdayShortLabels[idx],
                        ),
                        selected: selected,
                        onSelected: (_) {
                          setState(() {
                            _editDateOverride = false;
                            _selectedWeekday = wd;
                            _syncDefaultStopField();
                          });
                        },
                      ),
                    );
                  }),
                ),
              ),
              const SizedBox(height: 10),
              // Specific-date override toggle
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Egyedi napi felülírás (${dateFmt.format(_selectedDate)})',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                              Text(
                                'Csak erre a dátumra érvényes indulás / megálló',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: scheme.onSurface.withValues(alpha: 0.62),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Switch.adaptive(
                          value: _editDateOverride,
                          onChanged: (val) async {
                            setState(() {
                              _editDateOverride = val;
                              _syncDefaultStopField();
                            });
                            if (!val &&
                                _config.dateOverrides.containsKey(
                                  CommutePlanConfig.dateKey(_selectedDate),
                                )) {
                              await CommutePlanService.instance.saveDateOverride(
                                widget.accountKey,
                                _selectedDate,
                                null,
                              );
                              if (mounted) setState(() {});
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _MenetrendAutocompleteField<TransitStopResult>(
                      fieldKey: const ValueKey<String>(
                        'commute-default-stop-field',
                      ),
                      controller: _defaultStopCtrl,
                      labelText: _editDateOverride
                          ? 'Alap felszállóhely ezen a napon'
                          : 'Alap felszállóhely (${_kWeekdayLabels[_selectedWeekday - 1]})',
                      hintText: 'pl. Iskola előtti megálló vagy Otthon',
                      prefixIcon: Icons.place_outlined,
                      onSearch: _menetrendService.searchStops,
                      itemTitle: (s) => s.name,
                      itemValue: (s) => s.name,
                      onChanged: (val) {
                        _saveActiveSchedule(
                          schedule.copyWith(defaultBoardingStop: val.trim()),
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _editDateOverride
                          ? 'Járatok (${dateFmt.format(_selectedDate)})'
                          : 'Járatok (${_kWeekdayLabels[_selectedWeekday - 1]})',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    key: const ValueKey<String>('commute-add-leg-btn'),
                    onPressed: () => _openLegEditor(),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Új járat'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (legs.isEmpty)
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: cardBorder),
                  ),
                  child: Text(
                    'Még nincs rögzített járat ehhez a naphoz. Koppints az "Új járat" gombra reggeli indulás, hazautazás, helyi átszállás és B-terv hozzáadásához.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurface.withValues(alpha: 0.68),
                    ),
                  ),
                )
              else
                for (final leg in legs) ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: cardBorder),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: commuteModeAccent(leg.mode, scheme)
                                .withValues(alpha: 0.16),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            commuteModeIcon(leg.mode),
                            size: 20,
                            color: commuteModeAccent(leg.mode, scheme),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${leg.departureTime} • ${leg.displayDirectionLabel}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.5,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${leg.mode.label} ${leg.line} • ${leg.boardingStop} -> ${leg.destinationStop}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurface.withValues(alpha: 0.7),
                                ),
                              ),
                              if (leg.feederLegs.isNotEmpty ||
                                  leg.alternatives.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 3),
                                  child: Text(
                                    [
                                      if (leg.feederLegs.isNotEmpty)
                                        '${leg.feederLegs.length} helyi átszállás',
                                      if (leg.alternatives.isNotEmpty)
                                        '${leg.alternatives.length} B-terv',
                                    ].join(' • '),
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: scheme.primary,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Szerkesztés',
                          icon: const Icon(Icons.edit_outlined, size: 19),
                          onPressed: () => _openLegEditor(leg),
                        ),
                        IconButton(
                          tooltip: 'Törlés',
                          icon: Icon(
                            Icons.delete_outline_rounded,
                            size: 19,
                            color: scheme.error,
                          ),
                          onPressed: () async {
                            final nextLegs = schedule.legs
                                .where((item) => item.id != leg.id)
                                .toList(growable: false);
                            await _saveActiveSchedule(
                              schedule.copyWith(legs: nextLegs),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              const SizedBox(height: 8),
              FilledButton(
                onPressed: () {
                  TintaToast.success(context, 'Utazási terv mentve');
                  Navigator.of(context).pop();
                },
                child: const Text('Kész'),
              ),
            ],
          ),
        ),
    );
  }
}

class _CommuteLegEditorModal extends StatefulWidget {
  final CommuteTransitLeg initialLeg;
  final UserProfilePrefs? prefs;
  final MenetrendService menetrendService;

  const _CommuteLegEditorModal({
    required this.initialLeg,
    this.prefs,
    required this.menetrendService,
  });

  @override
  State<_CommuteLegEditorModal> createState() => _CommuteLegEditorModalState();
}

class _CommuteLegEditorModalState extends State<_CommuteLegEditorModal> {
  late CommuteLegDirection _direction = widget.initialLeg.direction;
  late CommuteTransitMode _mode = widget.initialLeg.mode;
  late final TextEditingController _customLabelCtrl =
      TextEditingController(text: widget.initialLeg.customLabel ?? '');
  late final TextEditingController _lineCtrl =
      TextEditingController(text: widget.initialLeg.line);
  late final TextEditingController _boardingCtrl =
      TextEditingController(text: widget.initialLeg.boardingStop);
  late final TextEditingController _destCtrl =
      TextEditingController(text: widget.initialLeg.destinationStop);
  late final TextEditingController _depTimeCtrl =
      TextEditingController(text: widget.initialLeg.departureTime);
  late final TextEditingController _arrTimeCtrl =
      TextEditingController(text: widget.initialLeg.arrivalTime ?? '');
  late final List<CommuteFeederLeg> _feeders =
      List<CommuteFeederLeg>.from(widget.initialLeg.feederLegs);
  late final List<CommuteAlternativeOption> _alternatives =
      List<CommuteAlternativeOption>.from(widget.initialLeg.alternatives);

  @override
  void dispose() {
    _customLabelCtrl.dispose();
    _lineCtrl.dispose();
    _boardingCtrl.dispose();
    _destCtrl.dispose();
    _depTimeCtrl.dispose();
    _arrTimeCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickTime(TextEditingController ctrl) async {
    final parts = ctrl.text.trim().split(':');
    final initial = parts.length == 2
        ? TimeOfDay(
            hour: (int.tryParse(parts[0]) ?? 7).clamp(0, 23),
            minute: (int.tryParse(parts[1]) ?? 0).clamp(0, 59),
          )
        : const TimeOfDay(hour: 7, minute: 30);
    final picked = await showTimePicker(context: context, initialTime: initial);
    if (picked == null) return;
    ctrl.text =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    setState(() {});
  }

  Future<void> _addFeederLeg() async {
    final lineCtrl = TextEditingController();
    final fromCtrl = TextEditingController();
    final toCtrl = TextEditingController();
    final depCtrl = TextEditingController(text: '06:50');
    var mode = CommuteTransitMode.local;

    final created = await showFloatingGlassSheet<CommuteFeederLeg>(
      context: context,
      prefs: widget.prefs,
      useRootNavigator: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => FrostedBottomSheetSurface(
          prefs: widget.prefs,
          showDragHandle: true,
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 20),
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Helyi járat / átszállás',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final m in CommuteTransitMode.values)
                      ChoiceChip(
                        label: Text(m.label),
                        selected: mode == m,
                        onSelected: (_) => setSheetState(() => mode = m),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                _MenetrendAutocompleteField<TransitRouteSuggestion>(
                  controller: lineCtrl,
                  labelText: 'Járat / vonalszám (pl. 24-es)',
                  prefixIcon: Icons.directions_transit_outlined,
                  minQueryLength: 1,
                  useOutlineBorder: false,
                  onSearch: widget.menetrendService.searchRoutes,
                  itemTitle: (r) => r.displayLine,
                  itemSubtitle: (r) =>
                      r.longName.isNotEmpty && r.longName != r.displayLine
                          ? r.longName
                          : null,
                  itemIcon: (r) => r.mode == MenetrendTransportMode.rail
                      ? Icons.train_rounded
                      : Icons.directions_bus_rounded,
                  itemValue: (r) => r.displayLine,
                ),
                const SizedBox(height: 8),
                _MenetrendAutocompleteField<TransitStopResult>(
                  controller: fromCtrl,
                  labelText: 'Honnan (felszállóhely)',
                  prefixIcon: Icons.place_outlined,
                  useOutlineBorder: false,
                  onSearch: widget.menetrendService.searchStops,
                  itemTitle: (s) => s.name,
                  itemValue: (s) => s.name,
                ),
                const SizedBox(height: 8),
                _MenetrendAutocompleteField<TransitStopResult>(
                  controller: toCtrl,
                  labelText: 'Hova (átszállás)',
                  prefixIcon: Icons.flag_outlined,
                  useOutlineBorder: false,
                  onSearch: widget.menetrendService.searchStops,
                  itemTitle: (s) => s.name,
                  itemValue: (s) => s.name,
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: depCtrl,
                  scrollPadding: const EdgeInsets.only(bottom: 96.0),
                  decoration: const InputDecoration(
                    labelText: 'Indulás (HH:mm)',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: () {
                    Navigator.of(ctx).pop(
                      CommuteFeederLeg(
                        id: 'f_${DateTime.now().microsecondsSinceEpoch}',
                        mode: mode,
                        line: lineCtrl.text.trim(),
                        fromStop: fromCtrl.text.trim(),
                        toStop: toCtrl.text.trim(),
                        departureTime: depCtrl.text.trim().isEmpty
                            ? '07:00'
                            : depCtrl.text.trim(),
                      ),
                    );
                  },
                  child: const Text('Hozzáadás'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (created != null && mounted) {
      setState(() => _feeders.add(created));
    }
  }

  Future<void> _addAlternativeOption() async {
    final lineCtrl = TextEditingController(text: _lineCtrl.text);
    final stopCtrl = TextEditingController(text: _boardingCtrl.text);
    final depCtrl = TextEditingController(text: '07:45');
    final noteCtrl = TextEditingController();

    final created = await showFloatingGlassSheet<CommuteAlternativeOption>(
      context: context,
      prefs: widget.prefs,
      useRootNavigator: true,
      builder: (ctx) => FrostedBottomSheetSurface(
        prefs: widget.prefs,
        showDragHandle: true,
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 20),
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Alternatív járat / B-terv',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: depCtrl,
                scrollPadding: const EdgeInsets.only(bottom: 96.0),
                decoration: const InputDecoration(
                  labelText: 'Indulási idő (HH:mm)',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              _MenetrendAutocompleteField<TransitRouteSuggestion>(
                controller: lineCtrl,
                labelText: 'Járat (pl. S30 vagy 8020)',
                prefixIcon: Icons.directions_transit_outlined,
                minQueryLength: 1,
                useOutlineBorder: false,
                onSearch: widget.menetrendService.searchRoutes,
                itemTitle: (r) => r.displayLine,
                itemSubtitle: (r) =>
                    r.longName.isNotEmpty && r.longName != r.displayLine
                        ? r.longName
                        : null,
                itemIcon: (r) => r.mode == MenetrendTransportMode.rail
                    ? Icons.train_rounded
                    : Icons.directions_bus_rounded,
                itemValue: (r) => r.displayLine,
              ),
              const SizedBox(height: 8),
              _MenetrendAutocompleteField<TransitStopResult>(
                controller: stopCtrl,
                labelText: 'Felszállóhely',
                prefixIcon: Icons.place_outlined,
                useOutlineBorder: false,
                onSearch: widget.menetrendService.searchStops,
                itemTitle: (s) => s.name,
                itemValue: (s) => s.name,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: noteCtrl,
                scrollPadding: const EdgeInsets.only(bottom: 96.0),
                decoration: const InputDecoration(
                  labelText: 'Megjegyzés (opcionális)',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: () {
                  Navigator.of(ctx).pop(
                    CommuteAlternativeOption(
                      id: 'alt_${DateTime.now().microsecondsSinceEpoch}',
                      line: lineCtrl.text.trim(),
                      stop: stopCtrl.text.trim(),
                      departureTime: depCtrl.text.trim(),
                      note: noteCtrl.text.trim(),
                    ),
                  );
                },
                child: const Text('B-terv mentése'),
              ),
            ],
          ),
        ),
      ),
    );
    if (created != null && mounted) {
      setState(() => _alternatives.add(created));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final cardBg = isDark ? _kCommuteOledSurface : scheme.surfaceContainerLow;
    final cardBorder = isDark
        ? _kCommuteOledBorder
        : scheme.outlineVariant.withValues(alpha: 0.42);

    return FrostedBottomSheetSurface(
      prefs: widget.prefs,
      showDragHandle: true,
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 22),
      child: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: const FloatingSheetScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Járat szerkesztése',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  PopupTopCloseButton(
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                children: [
                  for (final dir in CommuteLegDirection.values)
                    ChoiceChip(
                      label: Text(dir.label),
                      selected: _direction == dir,
                      onSelected: (_) => setState(() => _direction = dir),
                    ),
                ],
              ),
              if (_direction == CommuteLegDirection.custom) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _customLabelCtrl,
                  scrollPadding: const EdgeInsets.only(bottom: 96.0),
                  decoration: const InputDecoration(
                    labelText: 'Egyéni címke (pl. Edzésre indulás)',
                    isDense: true,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                children: [
                  for (final m in CommuteTransitMode.values)
                    ChoiceChip(
                      avatar: Icon(commuteModeIcon(m), size: 16),
                      label: Text(m.label),
                      selected: _mode == m,
                      onSelected: (_) => setState(() => _mode = m),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              _MenetrendAutocompleteField<TransitRouteSuggestion>(
                fieldKey: const ValueKey<String>('commute-leg-line-field'),
                controller: _lineCtrl,
                labelText: 'Járatszám / vonal (pl. 8020, S30)',
                prefixIcon: Icons.directions_transit_outlined,
                minQueryLength: 1,
                onSearch: widget.menetrendService.searchRoutes,
                itemTitle: (r) => r.displayLine,
                itemSubtitle: (r) =>
                    r.longName.isNotEmpty && r.longName != r.displayLine
                        ? r.longName
                        : null,
                itemIcon: (r) => r.mode == MenetrendTransportMode.rail
                    ? Icons.train_rounded
                    : Icons.directions_bus_rounded,
                itemValue: (r) => r.displayLine,
                onSelected: (r) {
                  setState(() {
                    _mode = r.mode == MenetrendTransportMode.rail
                        ? CommuteTransitMode.train
                        : (_mode == CommuteTransitMode.local
                            ? CommuteTransitMode.local
                            : CommuteTransitMode.bus);
                  });
                },
              ),
              const SizedBox(height: 8),
              _MenetrendAutocompleteField<TransitStopResult>(
                fieldKey: const ValueKey<String>('commute-leg-boarding-field'),
                controller: _boardingCtrl,
                labelText: 'Felszállóhely',
                prefixIcon: Icons.place_outlined,
                onSearch: widget.menetrendService.searchStops,
                itemTitle: (s) => s.name,
                itemValue: (s) => s.name,
              ),
              const SizedBox(height: 8),
              _MenetrendAutocompleteField<TransitStopResult>(
                fieldKey: const ValueKey<String>('commute-leg-dest-field'),
                controller: _destCtrl,
                labelText: 'Leszállóhely / célállomás',
                prefixIcon: Icons.flag_outlined,
                onSearch: widget.menetrendService.searchStops,
                itemTitle: (s) => s.name,
                itemValue: (s) => s.name,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey<String>('commute-leg-dep-field'),
                      controller: _depTimeCtrl,
                      scrollPadding: const EdgeInsets.only(bottom: 96.0),
                      decoration: InputDecoration(
                        labelText: 'Indulás (HH:mm)',
                        isDense: true,
                        suffixIcon: IconButton(
                          icon: const Icon(Icons.schedule_rounded, size: 18),
                          onPressed: () => _pickTime(_depTimeCtrl),
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _arrTimeCtrl,
                      scrollPadding: const EdgeInsets.only(bottom: 96.0),
                      decoration: InputDecoration(
                        labelText: 'Érkezés (opcionális)',
                        isDense: true,
                        suffixIcon: IconButton(
                          icon: const Icon(Icons.schedule_rounded, size: 18),
                          onPressed: () => _pickTime(_arrTimeCtrl),
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Helyi járatok / átszállás',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _addFeederLeg,
                          icon: const Icon(Icons.add_rounded, size: 17),
                          label: const Text('Hozzáadás'),
                        ),
                      ],
                    ),
                    for (int i = 0; i < _feeders.length; i++)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${_feeders[i].departureTime} • ${_feeders[i].mode.label} ${_feeders[i].line}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${_feeders[i].fromStop} -> ${_feeders[i].toStop}',
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () =>
                              setState(() => _feeders.removeAt(i)),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Alternatív járatok / B-tervek',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFFF59E0B),
                            ),
                          ),
                        ),
                        TextButton.icon(
                          key: const ValueKey<String>('commute-add-bplan-btn'),
                          onPressed: _addAlternativeOption,
                          icon: const Icon(Icons.add_rounded, size: 17),
                          label: const Text('B-terv'),
                        ),
                      ],
                    ),
                    for (int i = 0; i < _alternatives.length; i++)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${_alternatives[i].departureTime} • ${_alternatives[i].line}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          [
                            if (_alternatives[i].stop.isNotEmpty)
                              _alternatives[i].stop,
                            if (_alternatives[i].note.isNotEmpty)
                              _alternatives[i].note,
                          ].join(' • '),
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () =>
                              setState(() => _alternatives.removeAt(i)),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                key: const ValueKey<String>('commute-leg-save-btn'),
                onPressed: () {
                  final arr = _arrTimeCtrl.text.trim();
                  final dep = _depTimeCtrl.text.trim().isEmpty
                      ? '07:00'
                      : _depTimeCtrl.text.trim();
                  Navigator.of(context).pop(
                    widget.initialLeg.copyWith(
                      direction: _direction,
                      customLabel: _customLabelCtrl.text.trim(),
                      clearCustomLabel:
                          _direction != CommuteLegDirection.custom,
                      mode: _mode,
                      line: _lineCtrl.text.trim(),
                      boardingStop: _boardingCtrl.text.trim(),
                      destinationStop: _destCtrl.text.trim(),
                      departureTime: dep,
                      arrivalTime: arr.isEmpty ? null : arr,
                      clearArrivalTime: arr.isEmpty,
                      feederLegs: _feeders,
                      alternatives: _alternatives,
                    ),
                  );
                },
                icon: const Icon(Icons.check_rounded, size: 18),
                label: const Text('Járat mentése'),
              ),
            ],
          ),
        ),
    );
  }
}
