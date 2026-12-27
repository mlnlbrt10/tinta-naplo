import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/token_storage_service.dart';
import '../utils/uwu_helper.dart';
import 'animation_helpers.dart';
import 'frosted_inspection_modal.dart';
import 'glass_card.dart';
import 'tinta_toast.dart';

/// Opens the "Navigációs sáv testreszabása" floating sheet allowing the user
/// to toggle active bottom navigation destinations (min 2, max 5) and
/// reorder them via drag-and-drop or up/down arrows, persisting immediately
/// via [onPrefsChanged] and [TokenStorageService.saveProfilePrefsToSharedPrefs].
Future<void> showBottomNavCustomizerSheet({
  required BuildContext context,
  required UserProfilePrefs prefs,
  required ValueChanged<UserProfilePrefs> onPrefsChanged,
}) {
  HapticFeedback.lightImpact();
  return showFloatingGlassSheet<void>(
    context: context,
    prefs: prefs,
    barrierColor: resolveSoftBlurBarrierColor(context, prefs: prefs),
    builder: (sheetCtx) => _BottomNavCustomizerSheet(
      prefs: prefs,
      onPrefsChanged: onPrefsChanged,
    ),
  );
}

class _BottomNavCustomizerSheet extends StatefulWidget {
  final UserProfilePrefs prefs;
  final ValueChanged<UserProfilePrefs> onPrefsChanged;

  const _BottomNavCustomizerSheet({
    required this.prefs,
    required this.onPrefsChanged,
  });

  @override
  State<_BottomNavCustomizerSheet> createState() =>
      _BottomNavCustomizerSheetState();
}

class _BottomNavCustomizerSheetState extends State<_BottomNavCustomizerSheet> {
  late UserProfilePrefs _currentPrefs;
  late List<BottomNavDestination> _selected;

  @override
  void initState() {
    super.initState();
    _currentPrefs = widget.prefs;
    _selected = List<BottomNavDestination>.from(
      widget.prefs.bottomNavDestinations,
    );
  }

  void _commit(List<BottomNavDestination> next) {
    final sanitized = BottomNavDestination.sanitize(next);
    final updated = _currentPrefs.withBottomNavDestinations(sanitized);
    setState(() {
      _selected = List<BottomNavDestination>.from(sanitized);
      _currentPrefs = updated;
    });
    widget.onPrefsChanged(updated);
    unawaited(TokenStorageService.saveProfilePrefsToSharedPrefs(updated));
  }

  bool get _isDefaultOrder {
    const defaults = BottomNavDestination.defaultTabs;
    if (_selected.length != defaults.length) return false;
    for (int i = 0; i < defaults.length; i++) {
      if (_selected[i] != defaults[i]) return false;
    }
    return true;
  }

  void _removeDestination(BottomNavDestination dest) {
    if (_selected.length <= BottomNavDestination.minTabs) {
      HapticFeedback.heavyImpact();
      TintaToast.info(
        context,
        uwuLabel(
          'Legalább ${BottomNavDestination.minTabs} fülnek aktívnak kell maradnia.',
          enabled: _currentPrefs.uwuModeEnabled,
        ),
      );
      return;
    }
    HapticFeedback.selectionClick();
    _commit(_selected.where((d) => d != dest).toList());
  }

  void _addDestination(BottomNavDestination dest) {
    if (_selected.contains(dest)) return;
    if (_selected.length >= BottomNavDestination.maxTabs) {
      HapticFeedback.heavyImpact();
      TintaToast.info(
        context,
        uwuLabel(
          'Legfeljebb ${BottomNavDestination.maxTabs} fül lehet a navigációs sávban.',
          enabled: _currentPrefs.uwuModeEnabled,
        ),
      );
      return;
    }
    HapticFeedback.selectionClick();
    _commit([..._selected, dest]);
  }

  void _moveDestination(int fromIndex, int toIndex) {
    if (toIndex < 0 || toIndex >= _selected.length || fromIndex == toIndex) {
      return;
    }
    HapticFeedback.selectionClick();
    final next = List<BottomNavDestination>.from(_selected);
    final item = next.removeAt(fromIndex);
    next.insert(toIndex, item);
    _commit(next);
  }

  void _onReorder(int oldIndex, int newIndex) {
    if (oldIndex == newIndex ||
        oldIndex < 0 ||
        oldIndex >= _selected.length ||
        newIndex < 0 ||
        newIndex >= _selected.length) {
      return;
    }
    HapticFeedback.selectionClick();
    final next = List<BottomNavDestination>.from(_selected);
    final item = next.removeAt(oldIndex);
    next.insert(newIndex, item);
    _commit(next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final uwuOn = _currentPrefs.uwuModeEnabled;
    final closeMode = _currentPrefs.modalCloseMode;
    final hairline = scheme.onSurface.withValues(alpha: isDark ? 0.08 : 0.07);
    final available = BottomNavDestination.values
        .where((d) => !_selected.contains(d))
        .toList(growable: false);

    return Align(
      alignment: Alignment.bottomCenter,
      heightFactor: 1.0,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 560,
          maxHeight:
              (MediaQuery.sizeOf(context).height * 0.86).clamp(340.0, 820.0),
        ),
        child: FrostedBottomSheetSurface(
          key: const ValueKey<String>('bottom-nav-customizer-sheet'),
          prefs: _currentPrefs,
          topRadius: 26,
          showDragHandle: true,
          includeSafeAreaBottom: true,
          padding: EdgeInsets.zero,
          child: RepaintBoundary(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 6, 22, 14),
                  child: Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: scheme.primary.withValues(alpha: 0.14),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: scheme.primary.withValues(alpha: 0.28),
                          ),
                        ),
                        child: Icon(
                          Icons.dashboard_customize_rounded,
                          size: 21,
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
                                'Navigációs sáv testreszabása',
                                enabled: uwuOn,
                              ),
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontSize: 17.5,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -0.3,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              uwuLabel(
                                'Válassz 2–5 fület és állítsd be a sorrendjüket',
                                enabled: uwuOn,
                              ),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurface.withValues(alpha: 0.68),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (closeMode.showTopX) ...[
                        const SizedBox(width: 8),
                        PopupTopCloseButton(
                          onTap: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ],
                  ),
                ),
                Divider(height: 1, thickness: 1, color: hairline),
                Flexible(
                  fit: FlexFit.loose,
                  child: SingleChildScrollView(
                    physics: const FloatingSheetScrollPhysics(
                      parent: AlwaysScrollableScrollPhysics(),
                    ),
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                uwuLabel(
                                  'Aktív fülek: ${_selected.length} / ${BottomNavDestination.maxTabs} (min. ${BottomNavDestination.minTabs})',
                                  enabled: uwuOn,
                                ),
                                style: theme.textTheme.labelLarge?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: scheme.onSurface.withValues(alpha: 0.85),
                                ),
                              ),
                            ),
                            if (!_isDefaultOrder)
                              TextButton.icon(
                                key: const ValueKey<String>(
                                  'nav-customizer-reset-btn',
                                ),
                                onPressed: () {
                                  HapticFeedback.selectionClick();
                                  _commit(BottomNavDestination.defaultTabs);
                                },
                                icon: const Icon(
                                  Icons.restart_alt_rounded,
                                  size: 16,
                                ),
                                label: Text(
                                  uwuLabel('Alapértelmezett', enabled: uwuOn),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ReorderableListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          buildDefaultDragHandles: false,
                          itemCount: _selected.length,
                          onReorderItem: _onReorder,
                          proxyDecorator: (child, index, animation) {
                            return Material(
                              type: MaterialType.transparency,
                              child: child,
                            );
                          },
                          itemBuilder: (context, index) {
                            final dest = _selected[index];
                            final canRemove =
                                _selected.length > BottomNavDestination.minTabs;
                            return Container(
                              key: ValueKey<String>(
                                'nav-customizer-active-${dest.id}',
                              ),
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.primary.withValues(
                                  alpha: isDark ? 0.12 : 0.08,
                                ),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: scheme.primary.withValues(alpha: 0.34),
                                ),
                              ),
                              child: Row(
                                children: [
                                  ReorderableDragStartListener(
                                    index: index,
                                    child: Padding(
                                      padding: const EdgeInsets.only(right: 8),
                                      child: Icon(
                                        Icons.drag_handle_rounded,
                                        size: 20,
                                        color: scheme.onSurface
                                            .withValues(alpha: 0.54),
                                      ),
                                    ),
                                  ),
                                  Container(
                                    width: 36,
                                    height: 36,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: scheme.primary
                                          .withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(11),
                                    ),
                                    child: Icon(
                                      dest.selectedIcon,
                                      size: 19,
                                      color: scheme.primary,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          uwuLabel(
                                            dest.label,
                                            enabled: uwuOn,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodyMedium
                                              ?.copyWith(
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        const SizedBox(height: 1),
                                        Text(
                                          uwuLabel(
                                            dest.description,
                                            enabled: uwuOn,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                            color: scheme.onSurface
                                                .withValues(alpha: 0.65),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 30,
                                      minHeight: 30,
                                    ),
                                    tooltip: uwuLabel(
                                      'Mozgatás fel',
                                      enabled: uwuOn,
                                    ),
                                    onPressed: index > 0
                                        ? () =>
                                            _moveDestination(index, index - 1)
                                        : null,
                                    icon: Icon(
                                      Icons.keyboard_arrow_up_rounded,
                                      size: 20,
                                      color: index > 0
                                          ? scheme.onSurface
                                              .withValues(alpha: 0.72)
                                          : scheme.onSurface
                                              .withValues(alpha: 0.22),
                                    ),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 30,
                                      minHeight: 30,
                                    ),
                                    tooltip: uwuLabel(
                                      'Mozgatás le',
                                      enabled: uwuOn,
                                    ),
                                    onPressed: index < _selected.length - 1
                                        ? () =>
                                            _moveDestination(index, index + 1)
                                        : null,
                                    icon: Icon(
                                      Icons.keyboard_arrow_down_rounded,
                                      size: 20,
                                      color: index < _selected.length - 1
                                          ? scheme.onSurface
                                              .withValues(alpha: 0.72)
                                          : scheme.onSurface
                                              .withValues(alpha: 0.22),
                                    ),
                                  ),
                                  IconButton(
                                    key: ValueKey<String>(
                                      'nav-customizer-remove-${dest.id}',
                                    ),
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 32,
                                      minHeight: 32,
                                    ),
                                    tooltip: uwuLabel(
                                      'Eltávolítás',
                                      enabled: uwuOn,
                                    ),
                                    onPressed: () => _removeDestination(dest),
                                    icon: Icon(
                                      Icons.remove_circle_outline_rounded,
                                      size: 20,
                                      color: canRemove
                                          ? const Color(0xFFEF4444)
                                              .withValues(alpha: 0.85)
                                          : scheme.onSurface
                                              .withValues(alpha: 0.24),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                        if (available.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(
                            uwuLabel(
                              'Elérhető további fülek',
                              enabled: uwuOn,
                            ),
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: scheme.onSurface.withValues(alpha: 0.78),
                            ),
                          ),
                          const SizedBox(height: 8),
                          for (final dest in available)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: TactileBounce(
                                key: ValueKey<String>(
                                  'nav-customizer-inactive-${dest.id}',
                                ),
                                pressedScale: 0.985,
                                onTap: () => _addDestination(dest),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 11,
                                  ),
                                  decoration: BoxDecoration(
                                    color: scheme.onSurface.withValues(
                                      alpha: isDark ? 0.045 : 0.03,
                                    ),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: hairline),
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 36,
                                        height: 36,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: scheme.onSurface.withValues(
                                            alpha: isDark ? 0.08 : 0.06,
                                          ),
                                          borderRadius:
                                              BorderRadius.circular(11),
                                        ),
                                        child: Icon(
                                          dest.icon,
                                          size: 19,
                                          color: scheme.onSurface
                                              .withValues(alpha: 0.78),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              uwuLabel(
                                                dest.label,
                                                enabled: uwuOn,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme.textTheme.bodyMedium
                                                  ?.copyWith(
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            const SizedBox(height: 1),
                                            Text(
                                              uwuLabel(
                                                dest.description,
                                                enabled: uwuOn,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme.textTheme.labelSmall
                                                  ?.copyWith(
                                                color: scheme.onSurface
                                                    .withValues(alpha: 0.62),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Icon(
                                        Icons.add_circle_outline_rounded,
                                        size: 21,
                                        color: _selected.length <
                                                BottomNavDestination.maxTabs
                                            ? scheme.primary
                                            : scheme.onSurface
                                                .withValues(alpha: 0.28),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (closeMode.showBottomButton)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                    child: PopupBottomCloseButton(
                      onTap: () => Navigator.of(context).pop(),
                      uwuEnabled: uwuOn,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
