import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/oled_theme.dart';
import 'tinta_liquid_glass.dart';

const Set<Factory<OneSequenceGestureRecognizer>>
    _iosSwitchGestureRecognizers = <Factory<OneSequenceGestureRecognizer>>{
  Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
};

/// Maps common Material icons used across Tinta Napló to crisp Apple SF Symbols
/// for native SwiftUI `GlassEffectContainer` controls on iOS.
String sfSymbolForMaterialIcon(IconData? icon) {
  if (icon == null) return '';
  final code = icon.codePoint;
  if (code == Icons.home_outlined.codePoint) return 'house';
  if (code == Icons.home_rounded.codePoint) return 'house.fill';
  if (code == Icons.star_outline_rounded.codePoint) return 'star';
  if (code == Icons.star_rounded.codePoint) return 'star.fill';
  if (code == Icons.calendar_month_outlined.codePoint) return 'calendar';
  if (code == Icons.calendar_month_rounded.codePoint) return 'calendar';
  if (code == Icons.timer_outlined.codePoint) return 'clock';
  if (code == Icons.timer_rounded.codePoint) return 'clock.fill';
  if (code == Icons.mail_outline_rounded.codePoint) return 'envelope';
  if (code == Icons.mail_rounded.codePoint) return 'envelope.fill';
  if (code == Icons.mark_email_unread_rounded.codePoint) return 'envelope.badge';
  if (code == Icons.menu_book_outlined.codePoint) return 'book';
  if (code == Icons.menu_book_rounded.codePoint) return 'book.fill';
  if (code == Icons.account_balance_wallet_outlined.codePoint) {
    return 'creditcard';
  }
  if (code == Icons.account_balance_wallet_rounded.codePoint) {
    return 'creditcard.fill';
  }
  if (code == Icons.chevron_left_rounded.codePoint) return 'chevron.left';
  if (code == Icons.chevron_right_rounded.codePoint) return 'chevron.right';
  if (code == Icons.date_range_rounded.codePoint) return 'calendar';
  if (code == Icons.view_day_rounded.codePoint) return 'list.bullet';
  if (code == Icons.view_week_rounded.codePoint) return 'rectangle.split.3x1';
  if (code == Icons.tune_rounded.codePoint) return 'slider.horizontal.3';
  if (code == Icons.close_rounded.codePoint) return 'xmark';
  if (code == Icons.auto_fix_high_rounded.codePoint) return 'wand.and.stars';
  if (code == Icons.expand_less_rounded.codePoint) return 'chevron.up';
  if (code == Icons.add_rounded.codePoint) return 'plus';
  if (code == Icons.remove_rounded.codePoint) return 'minus';
  if (code == Icons.done_all_rounded.codePoint) return 'checkmark.circle';
  if (code == Icons.refresh_rounded.codePoint) return 'arrow.clockwise';
  if (code == Icons.view_stream_rounded.codePoint) return 'square.grid.2x2';
  if (code == Icons.assignment_late_rounded.codePoint) return 'doc.text';
  if (code == Icons.inbox_rounded.codePoint) return 'tray';
  if (code == Icons.send_rounded.codePoint) return 'paperplane';
  if (code == Icons.sort_by_alpha_rounded.codePoint) return 'textformat.abc';
  if (code == Icons.trending_up_rounded.codePoint) return 'arrow.up.right';
  if (code == Icons.trending_down_rounded.codePoint) return 'arrow.down.right';
  if (code == Icons.play_arrow_rounded.codePoint) return 'play.fill';
  if (code == Icons.play_circle_outline_rounded.codePoint) return 'play.circle';
  return 'sparkles';
}

/// Propagates whether the enclosing tab in a multi-tab `PageView` is currently
/// visible on screen so off-screen tabs unmount live `UiKitView` platform views
/// and avoid Impeller compositor collisions on iOS.
class NativeIosTabVisibilityScope extends InheritedWidget {
  final bool isVisible;

  const NativeIosTabVisibilityScope({
    super.key,
    required this.isVisible,
    required super.child,
  });

  static bool isVisibleOf(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<NativeIosTabVisibilityScope>()
            ?.isVisible ??
        true;
  }

  @override
  bool updateShouldNotify(covariant NativeIosTabVisibilityScope oldWidget) =>
      oldWidget.isVisible != isVisible;
}

/// Isolates a native iOS `UiKitView` inside a [RepaintBoundary] and removes it
/// from the compositor layer tree whenever:
/// 1. Its enclosing tab is inactive ([NativeIosTabVisibilityScope]), OR
/// 2. A modal bottom sheet / dialog is open above its route
///    (`modalOverlayOpen && !ModalRoute.isCurrent`).
///
/// Removing the underlying `UiKitView` completely eliminates Impeller
/// `FlutterOverlayView` z-ordering / opaque grey rectangle glitches over
/// modal sheets while keeping native glass controls *inside* the active modal
/// route live.
class NativeIosPlatformViewGuard extends StatelessWidget {
  final Widget child;
  final Widget placeholder;

  const NativeIosPlatformViewGuard({
    super.key,
    required this.child,
    required this.placeholder,
  });

  @override
  Widget build(BuildContext context) {
    final tabVisible = NativeIosTabVisibilityScope.isVisibleOf(context);
    if (!tabVisible) {
      return placeholder;
    }
    final routeIsCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    return ValueListenableBuilder<bool>(
      valueListenable: TintaLiquidGlassManager.modalOverlayOpen,
      child: RepaintBoundary(child: child),
      builder: (context, modalOpen, isolatedNativeChild) {
        if (modalOpen && !routeIsCurrent) {
          return placeholder;
        }
        return isolatedNativeChild!;
      },
    );
  }
}

bool _deepMapEquals(Map<String, dynamic>? a, Map<String, dynamic>? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null || a.length != b.length) return false;
  for (final key in a.keys) {
    if (!b.containsKey(key)) return false;
    final va = a[key];
    final vb = b[key];
    if (!_deepValueEquals(va, vb)) return false;
  }
  return true;
}

bool _deepValueEquals(dynamic a, dynamic b) {
  if (identical(a, b)) return true;
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (!_deepValueEquals(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key) || !_deepValueEquals(a[key], b[key])) {
        return false;
      }
    }
    return true;
  }
  return a == b;
}

/// Metadata describing a single tab in [NativeIosGlassTabBar].
class NativeIosGlassTabItem {
  final String title;
  final String sfSymbol;
  final String selectedSfSymbol;
  final bool hasBadge;
  final Color? badgeColor;

  const NativeIosGlassTabItem({
    required this.title,
    required this.sfSymbol,
    required this.selectedSfSymbol,
    this.hasBadge = false,
    this.badgeColor,
  });

  Map<String, dynamic> toMap() => <String, dynamic>{
        'title': title,
        'sfSymbol': sfSymbol.isNotEmpty ? sfSymbol : 'circle',
        'selectedSfSymbol': selectedSfSymbol.isNotEmpty
            ? selectedSfSymbol
            : (sfSymbol.isNotEmpty ? sfSymbol : 'circle.fill'),
        'hasBadge': hasBadge,
        'badgeColor': badgeColor?.toARGB32(),
      };
}

/// Native iOS UIKit `UITabBar` Liquid Glass floating tab bar
/// (`"tinta/native_ios_glass_tab_bar"`) with bidirectional `MethodChannel` sync.
class NativeIosGlassTabBar extends StatefulWidget {
  final int selectedIndex;
  final ValueChanged<int> onTabSelected;
  final List<NativeIosGlassTabItem> tabs;
  final double height;
  final double? contentHeight;
  final bool isMinimalist;

  const NativeIosGlassTabBar({
    super.key,
    required this.selectedIndex,
    required this.onTabSelected,
    required this.tabs,
    this.height = 54.0,
    this.contentHeight,
    this.isMinimalist = false,
  });

  @override
  State<NativeIosGlassTabBar> createState() => _NativeIosGlassTabBarState();
}

Widget _boundedUiKitView({
  double? explicitWidth,
  double? explicitHeight,
  required double defaultWidth,
  required double defaultHeight,
  required Widget child,
}) {
  return LayoutBuilder(
    builder: (context, constraints) {
      final rawW = explicitWidth ??
          (constraints.hasBoundedWidth && constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : defaultWidth);
      final rawH = explicitHeight ?? defaultHeight;
      final w = constraints.maxWidth.isFinite
          ? rawW.clamp(constraints.minWidth, constraints.maxWidth).toDouble()
          : rawW;
      final h = constraints.maxHeight.isFinite
          ? rawH.clamp(constraints.minHeight, constraints.maxHeight).toDouble()
          : rawH;
      return SizedBox(
        width: w,
        height: h,
        child: child,
      );
    },
  );
}

class _NativeIosGlassTabBarState extends State<NativeIosGlassTabBar> {
  MethodChannel? _channel;
  Map<String, dynamic>? _lastSentParams;
  late ThemeData _theme;

  Map<String, dynamic> _buildParams() => <String, dynamic>{
        'selectedIndex': widget.selectedIndex,
        'accentColor': _theme.colorScheme.primary.toARGB32(),
        'isDark': _theme.brightness == Brightness.dark,
        'isOled': OledTheme.isPureOledTheme(_theme),
        'isMinimalist': widget.isMinimalist,
        'height': widget.contentHeight ?? widget.height,
        'tabs': [for (final t in widget.tabs) t.toMap()],
      };

  void _syncParamsIfChanged() {
    final next = _buildParams();
    if (_deepMapEquals(_lastSentParams, next)) return;
    _lastSentParams = next;
    _channel?.invokeMethod<void>('update', next).catchError((_) {});
  }

  @override
  void didUpdateWidget(covariant NativeIosGlassTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncParamsIfChanged();
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  Widget _buildFallbackTabBar(
    BuildContext context, {
    required bool isDark,
    required bool isOled,
    required ColorScheme scheme,
    required bool interactive,
  }) {
    final bgColor = isDark
        ? (isOled
            ? const Color(0xE0080A0A)
            : Colors.white.withValues(alpha: 0.08))
        : Colors.black.withValues(alpha: 0.08);
    final borderColor = (isDark ? Colors.white : Colors.black)
        .withValues(alpha: isDark ? (isOled ? 0.12 : 0.16) : 0.16);
    final bar = Container(
      height: widget.height,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          for (int i = 0; i < widget.tabs.length; i++)
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: interactive ? () => widget.onTabSelected(i) : null,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Icon(
                            _fallbackIconForIndex(i),
                            size: widget.isMinimalist ? 18 : 22,
                            color: i == widget.selectedIndex
                                ? scheme.primary
                                : scheme.onSurface.withValues(alpha: 0.72),
                          ),
                          if (i == 3 && widget.tabs[i].hasBadge)
                            Positioned(
                              top: -2,
                              right: -4,
                              child: Container(
                                key: interactive
                                    ? const ValueKey<String>(
                                        'bottom-nav-absences-dot',
                                      )
                                    : null,
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: widget.tabs[i].badgeColor ?? Colors.red,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (!widget.isMinimalist)
                        Text(
                          widget.tabs[i].title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: i == widget.selectedIndex
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: i == widget.selectedIndex
                                ? scheme.primary
                                : scheme.onSurface.withValues(alpha: 0.72),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    if (interactive) return bar;
    return IgnorePointer(
      child: Material(type: MaterialType.transparency, child: bar),
    );
  }

  @override
  Widget build(BuildContext context) {
    _theme = Theme.of(context);
    final isDark = _theme.brightness == Brightness.dark;
    final isOled = OledTheme.isPureOledTheme(_theme);
    final scheme = _theme.colorScheme;

    if (!NativeIosLiquidGlassSurface.shouldUseNativeView) {
      return _buildFallbackTabBar(
        context,
        isDark: isDark,
        isOled: isOled,
        scheme: scheme,
        interactive: true,
      );
    }

    return _boundedUiKitView(
      explicitHeight: widget.height,
      defaultWidth: 320,
      defaultHeight: widget.height,
      child: NativeIosPlatformViewGuard(
        placeholder: _buildFallbackTabBar(
          context,
          isDark: isDark,
          isOled: isOled,
          scheme: scheme,
          interactive: false,
        ),
        child: UiKitView(
          viewType: 'tinta/native_ios_glass_tab_bar',
          creationParams: _buildParams(),
          creationParamsCodec: const StandardMessageCodec(),
          gestureRecognizers: _iosSwitchGestureRecognizers,
          onPlatformViewCreated: (int id) {
            final ch = MethodChannel('tinta/native_ios_glass_tab_bar_$id');
            _channel = ch;
            ch.setMethodCallHandler((call) async {
              if (call.method == 'onTabSelected' && call.arguments is int) {
                widget.onTabSelected(call.arguments as int);
              }
            });
            final params = _buildParams();
            _lastSentParams = params;
            // Re-sync current tabs/theme immediately in case Flutter rebuilt
            // while the native UiKitView was being instantiated.
            ch.invokeMethod<void>('update', params).catchError((_) {});
          },
        ),
      ),
    );
  }

  IconData _fallbackIconForIndex(int idx) {
    switch (idx) {
      case 0:
        return idx == widget.selectedIndex
            ? Icons.home_rounded
            : Icons.home_outlined;
      case 1:
        return idx == widget.selectedIndex
            ? Icons.star_rounded
            : Icons.star_outline_rounded;
      case 2:
        return idx == widget.selectedIndex
            ? Icons.calendar_month_rounded
            : Icons.calendar_month_outlined;
      default:
        return idx == widget.selectedIndex
            ? Icons.timer_rounded
            : Icons.timer_outlined;
    }
  }
}

/// Segment metadata for [NativeIosGlassSegmentedBar].
class NativeIosGlassSegmentItem {
  final Key? key;
  final String label;
  final String? subLabel;
  final String? sfSymbol;
  final IconData? fallbackIcon;
  final bool isHighlighted;

  const NativeIosGlassSegmentItem({
    this.key,
    required this.label,
    this.subLabel,
    this.sfSymbol,
    this.fallbackIcon,
    this.isHighlighted = false,
  });

  Map<String, dynamic> toMap() => <String, dynamic>{
        'label': label,
        'subLabel': (subLabel != null && subLabel!.isNotEmpty) ? subLabel : null,
        'sfSymbol': (sfSymbol != null && sfSymbol!.isNotEmpty) ? sfSymbol : null,
        'isHighlighted': isHighlighted,
      };
}

/// Native SwiftUI iOS 26 `GlassEffectContainer` segmented capsule bar
/// (`"tinta/native_ios_glass_segmented_bar"`).
class NativeIosGlassSegmentedBar extends StatefulWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final List<NativeIosGlassSegmentItem> items;
  final double height;
  final double fontSize;
  final bool isCapsuleTrack;
  final bool equalFlex;

  const NativeIosGlassSegmentedBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    required this.items,
    this.height = 42.0,
    this.fontSize = 12.0,
    this.isCapsuleTrack = false,
    this.equalFlex = false,
  });

  @override
  State<NativeIosGlassSegmentedBar> createState() =>
      _NativeIosGlassSegmentedBarState();
}

class _NativeIosGlassSegmentedBarState
    extends State<NativeIosGlassSegmentedBar> {
  MethodChannel? _channel;
  Map<String, dynamic>? _lastSentParams;
  late ThemeData _theme;

  Map<String, dynamic> _buildParams() => <String, dynamic>{
        'selectedIndex': widget.selectedIndex,
        'accentColor': _theme.colorScheme.primary.toARGB32(),
        'isDark': _theme.brightness == Brightness.dark,
        'isOled': OledTheme.isPureOledTheme(_theme),
        'fontSize': widget.fontSize,
        'height': widget.height,
        'isCapsuleTrack': widget.isCapsuleTrack,
        'equalFlex': true,
        'items': [for (final item in widget.items) item.toMap()],
      };

  void _syncParamsIfChanged() {
    final next = _buildParams();
    if (_deepMapEquals(_lastSentParams, next)) return;
    _lastSentParams = next;
    _channel?.invokeMethod<void>('update', next).catchError((_) {});
  }

  @override
  void didUpdateWidget(covariant NativeIosGlassSegmentedBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncParamsIfChanged();
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  Widget _buildFallbackBar(
    BuildContext context, {
    required bool isDark,
    required bool isOled,
    required ColorScheme scheme,
    required bool interactive,
  }) {
    final textDir = Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final effectiveEqualFlex = widget.equalFlex ||
        Theme.of(context).platform == TargetPlatform.iOS;

    double measureItemContentWidth(NativeIosGlassSegmentItem item) {
      double measureText(String text, double fontSize, FontWeight weight) {
        if (text.isEmpty) return 0.0;
        final tp = TextPainter(
          text: TextSpan(
            text: text,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: weight,
            ),
          ),
          maxLines: 1,
          textDirection: textDir,
          textScaler: textScaler,
        )..layout();
        return tp.width;
      }

      final hasSub = item.subLabel != null && item.subLabel!.isNotEmpty;
      if (hasSub) {
        final topW = measureText(item.label, widget.fontSize, FontWeight.w800);
        final subW = measureText(
          item.subLabel!,
          (widget.fontSize - 2.0).clamp(9.5, 11.5),
          FontWeight.w600,
        );
        return (topW > subW ? topW : subW) + 12.0;
      }
      final textW = measureText(item.label, widget.fontSize, FontWeight.w800);
      final iconW = item.fallbackIcon != null
          ? (14.0 + (item.label.isNotEmpty ? 4.0 : 0.0))
          : 0.0;
      return textW + iconW + 18.0;
    }

    Widget buildSegmentTile(int i, {double horizontalPadding = 8.0}) {
      final item = widget.items[i];
      final isSelected = i == widget.selectedIndex;
      final fgColor = isSelected ? scheme.primary : scheme.onSurface;
      final hasSub = item.subLabel != null && item.subLabel!.isNotEmpty;
      return InkWell(
        key: interactive ? item.key : null,
        borderRadius: BorderRadius.circular(999),
        onTap: interactive ? () => widget.onSelected(i) : null,
        child: Container(
          decoration: BoxDecoration(
            color: isSelected
                ? scheme.primary.withValues(alpha: isOled ? 0.24 : 0.18)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          alignment: Alignment.center,
          padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
          child: hasSub
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.label,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: widget.fontSize,
                        height: 1.08,
                        fontWeight:
                            isSelected ? FontWeight.w800 : FontWeight.w600,
                        color: fgColor,
                      ),
                    ),
                    Text(
                      item.subLabel!,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: (widget.fontSize - 2.0).clamp(9.5, 11.5),
                        height: 1.05,
                        color: scheme.onSurface.withValues(alpha: 0.72),
                      ),
                    ),
                  ],
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (item.fallbackIcon != null) ...[
                      Icon(
                        item.fallbackIcon,
                        size: 14,
                        color: fgColor,
                      ),
                      if (item.label.isNotEmpty) const SizedBox(width: 4),
                    ],
                    if (item.label.isNotEmpty)
                      Flexible(
                        child: Text(
                          item.label,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: widget.fontSize,
                            height: 1.08,
                            fontWeight:
                                isSelected ? FontWeight.w800 : FontWeight.w600,
                            color: fgColor,
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      );
    }

    final bar = LayoutBuilder(
      builder: (context, constraints) {
        final measuredWidths = [
          for (final item in widget.items) measureItemContentWidth(item),
        ];
        final totalRequired = measuredWidths.fold<double>(
          0.0,
          (sum, w) => sum + w,
        );
        final innerMaxWidth = constraints.hasBoundedWidth &&
                constraints.maxWidth.isFinite
            ? (constraints.maxWidth - 8.0)
            : double.infinity;
        final needsScroll = !effectiveEqualFlex &&
            innerMaxWidth.isFinite &&
            totalRequired > innerMaxWidth;

        return Container(
          height: widget.height,
          padding: const EdgeInsets.all(3),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: isDark
                ? (isOled
                    ? const Color(0xCC0A0C0B)
                    : Colors.white.withValues(alpha: 0.08))
                : Colors.black.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: (isDark ? Colors.white : Colors.black)
                  .withValues(alpha: isDark ? (isOled ? 0.12 : 0.14) : 0.14),
            ),
          ),
          child: needsScroll
              ? SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (int i = 0; i < widget.items.length; i++)
                        buildSegmentTile(i, horizontalPadding: 11.0),
                    ],
                  ),
                )
              : Row(
                  children: [
                    for (int i = 0; i < widget.items.length; i++)
                      Expanded(
                        flex: effectiveEqualFlex
                            ? 1
                            : measuredWidths[i].ceil().clamp(24, 1000),
                        child: buildSegmentTile(
                          i,
                          horizontalPadding: effectiveEqualFlex ? 4.0 : 8.0,
                        ),
                      ),
                  ],
                ),
        );
      },
    );
    if (interactive) return bar;
    return IgnorePointer(
      child: Material(type: MaterialType.transparency, child: bar),
    );
  }

  @override
  Widget build(BuildContext context) {
    _theme = Theme.of(context);
    final isDark = _theme.brightness == Brightness.dark;
    final isOled = OledTheme.isPureOledTheme(_theme);
    final scheme = _theme.colorScheme;

    if (!NativeIosLiquidGlassSurface.shouldUseNativeView) {
      return _buildFallbackBar(
        context,
        isDark: isDark,
        isOled: isOled,
        scheme: scheme,
        interactive: true,
      );
    }

    return _boundedUiKitView(
      explicitHeight: widget.height,
      defaultWidth: 320,
      defaultHeight: widget.height,
      child: NativeIosPlatformViewGuard(
        placeholder: _buildFallbackBar(
          context,
          isDark: isDark,
          isOled: isOled,
          scheme: scheme,
          interactive: false,
        ),
        child: UiKitView(
          viewType: 'tinta/native_ios_glass_segmented_bar',
          creationParams: _buildParams(),
          creationParamsCodec: const StandardMessageCodec(),
          gestureRecognizers: _iosSwitchGestureRecognizers,
          onPlatformViewCreated: (int id) {
            final ch =
                MethodChannel('tinta/native_ios_glass_segmented_bar_$id');
            _channel = ch;
            ch.setMethodCallHandler((call) async {
              if (call.method == 'onSegmentSelected' && call.arguments is int) {
                widget.onSelected(call.arguments as int);
              }
            });
            final params = _buildParams();
            _lastSentParams = params;
            // Re-sync current segments/theme immediately in case Flutter rebuilt
            // while the native UiKitView was being instantiated.
            ch.invokeMethod<void>('update', params).catchError((_) {});
          },
        ),
      ),
    );
  }
}

enum NativeIosGlassButtonShape {
  circle,
  capsule,
  roundedRect,
}

/// Native SwiftUI `.glassEffect(.regular.interactive())` button bridged via
/// `"tinta/native_ios_glass_button"`.
class NativeIosGlassButton extends StatefulWidget {
  final VoidCallback? onTap;
  final String title;
  final IconData? icon;
  final String? sfSymbol;
  final NativeIosGlassButtonShape shape;
  final double cornerRadius;
  final double? width;
  final double? height;
  final Color? tintColor;
  final Color? foregroundColor;
  final int badgeCount;
  final double fontSize;
  final double iconSize;

  const NativeIosGlassButton({
    super.key,
    required this.onTap,
    this.title = '',
    this.icon,
    this.sfSymbol,
    this.shape = NativeIosGlassButtonShape.capsule,
    this.cornerRadius = 18.0,
    this.width,
    this.height,
    this.tintColor,
    this.foregroundColor,
    this.badgeCount = 0,
    this.fontSize = 13.0,
    this.iconSize = 17.0,
  });

  @override
  State<NativeIosGlassButton> createState() => _NativeIosGlassButtonState();
}

class _NativeIosGlassButtonState extends State<NativeIosGlassButton> {
  MethodChannel? _channel;
  Map<String, dynamic>? _lastSentParams;
  late ThemeData _theme;

  Map<String, dynamic> _buildParams() {
    final isDark = _theme.brightness == Brightness.dark;
    final fg = widget.foregroundColor ??
        (isDark ? Colors.white : _theme.colorScheme.onSurface);
    final symbol = widget.sfSymbol ?? sfSymbolForMaterialIcon(widget.icon);
    return <String, dynamic>{
      'title': widget.title,
      'sfSymbol': symbol.isEmpty ? null : symbol,
      'shape': widget.shape.name,
      'cornerRadius': widget.cornerRadius,
      'tintColor': widget.tintColor?.toARGB32(),
      'foregroundColor': fg.toARGB32(),
      'isDark': isDark,
      'isOled': OledTheme.isPureOledTheme(_theme),
      'badgeCount': widget.badgeCount,
      'fontSize': widget.fontSize,
      'iconSize': widget.iconSize,
    };
  }

  void _syncParamsIfChanged() {
    final next = _buildParams();
    if (_deepMapEquals(_lastSentParams, next)) return;
    _lastSentParams = next;
    _channel?.invokeMethod<void>('update', next).catchError((_) {});
  }

  @override
  void didUpdateWidget(covariant NativeIosGlassButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncParamsIfChanged();
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  Widget _buildFallbackButton({
    required bool isDark,
    required bool isOled,
    required Color fg,
    required bool interactive,
  }) {
    final bgColor = widget.tintColor != null
        ? widget.tintColor!.withValues(alpha: isDark ? 0.20 : 0.12)
        : (isDark
            ? (isOled
                ? const Color(0xD90A0C0B)
                : Colors.white.withValues(alpha: 0.12))
            : Colors.black.withValues(alpha: 0.10));
    final borderColor = (isDark ? Colors.white : Colors.black)
        .withValues(alpha: isDark ? (isOled ? 0.12 : 0.16) : 0.08);
    final shape = widget.shape == NativeIosGlassButtonShape.circle
        ? CircleBorder(side: BorderSide(color: borderColor, width: 0.75))
        : RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(
              widget.shape == NativeIosGlassButtonShape.capsule
                  ? 999
                  : widget.cornerRadius,
            ),
            side: BorderSide(color: borderColor, width: 0.75),
          );
    final button = Material(
      color: bgColor,
      shape: shape,
      child: InkWell(
        customBorder: shape,
        onTap: interactive ? widget.onTap : null,
        child: Center(
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal:
                  widget.shape == NativeIosGlassButtonShape.circle ? 0 : 6,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.icon != null)
                    Icon(widget.icon, size: widget.iconSize, color: fg),
                  if (widget.icon != null && widget.title.isNotEmpty)
                    const SizedBox(width: 4),
                  if (widget.title.isNotEmpty)
                    Text(
                      widget.title,
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        fontSize: widget.fontSize,
                        fontWeight: FontWeight.w700,
                        color: fg,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final content = widget.badgeCount > 0
        ? Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(child: button),
              Positioned(
                top: -2,
                right: -2,
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    constraints:
                        const BoxConstraints(minWidth: 18, minHeight: 18),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFF5252),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: isDark ? Colors.black : Colors.white,
                        width: 1.5,
                      ),
                    ),
                    child: Text(
                      widget.badgeCount > 99 ? '99+' : '${widget.badgeCount}',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          )
        : button;
    if (interactive) return content;
    return IgnorePointer(child: content);
  }

  @override
  Widget build(BuildContext context) {
    _theme = Theme.of(context);
    final isDark = _theme.brightness == Brightness.dark;
    final isOled = OledTheme.isPureOledTheme(_theme);
    final fg = widget.foregroundColor ?? _theme.colorScheme.onSurface;

    if (!NativeIosLiquidGlassSurface.shouldUseNativeView) {
      return SizedBox(
        width: widget.width,
        height: widget.height,
        child: _buildFallbackButton(
          isDark: isDark,
          isOled: isOled,
          fg: fg,
          interactive: true,
        ),
      );
    }

    final resolvedHeight = widget.height ??
        (widget.shape == NativeIosGlassButtonShape.circle ? 38.0 : 42.0);
    final resolvedDefaultWidth = widget.width ??
        (widget.shape == NativeIosGlassButtonShape.circle
            ? resolvedHeight
            : (widget.title.isEmpty
                ? 48.0
                : (widget.title.length * (widget.fontSize * 0.68) + 40.0)
                    .clamp(72.0, 260.0)));
    return _boundedUiKitView(
      explicitWidth: widget.width ??
          (widget.shape == NativeIosGlassButtonShape.circle
              ? resolvedHeight
              : null),
      explicitHeight: resolvedHeight,
      defaultWidth: resolvedDefaultWidth,
      defaultHeight: resolvedHeight,
      child: NativeIosPlatformViewGuard(
        placeholder: _buildFallbackButton(
          isDark: isDark,
          isOled: isOled,
          fg: fg,
          interactive: false,
        ),
        child: UiKitView(
          viewType: 'tinta/native_ios_glass_button',
          creationParams: _buildParams(),
          creationParamsCodec: const StandardMessageCodec(),
          gestureRecognizers: _iosSwitchGestureRecognizers,
          onPlatformViewCreated: (int id) {
            final ch = MethodChannel('tinta/native_ios_glass_button_$id');
            _channel = ch;
            ch.setMethodCallHandler((call) async {
              if (call.method == 'onTap') {
                widget.onTap?.call();
              }
            });
            final params = _buildParams();
            _lastSentParams = params;
            ch.invokeMethod<void>('update', params).catchError((_) {});
          },
        ),
      ),
    );
  }
}

/// Native SwiftUI iOS `Toggle` switch (`"tinta/native_ios_glass_switch"`).
class NativeIosGlassSwitch extends StatefulWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color? activeColor;

  const NativeIosGlassSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.activeColor,
  });

  @override
  State<NativeIosGlassSwitch> createState() => _NativeIosGlassSwitchState();
}

class _NativeIosGlassSwitchState extends State<NativeIosGlassSwitch> {
  MethodChannel? _channel;
  late ThemeData _theme;

  Map<String, dynamic> _buildParams() {
    final isDark = _theme.brightness == Brightness.dark;
    final accent = widget.activeColor ??
        (isDark ? const Color(0xFF30D158) : const Color(0xFF34C759));
    return <String, dynamic>{
      'value': widget.value,
      'enabled': widget.onChanged != null,
      'accentColor': accent.toARGB32(),
      'isDark': isDark,
    };
  }

  @override
  void didUpdateWidget(covariant NativeIosGlassSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    _channel?.invokeMethod<void>('update', _buildParams()).catchError((_) {});
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _theme = Theme.of(context);
    if (!NativeIosLiquidGlassSurface.shouldUseNativeView) {
      return CupertinoSwitch(
        value: widget.value,
        onChanged: widget.onChanged,
        activeTrackColor: widget.activeColor,
      );
    }

    return SizedBox(
      width: 62,
      height: 36,
      child: NativeIosPlatformViewGuard(
        placeholder: CupertinoSwitch(
          value: widget.value,
          onChanged: widget.onChanged,
          activeTrackColor: widget.activeColor,
        ),
        child: UiKitView(
          viewType: 'tinta/native_ios_glass_switch',
          creationParams: _buildParams(),
          creationParamsCodec: const StandardMessageCodec(),
          gestureRecognizers: _iosSwitchGestureRecognizers,
          onPlatformViewCreated: (int id) {
            final ch = MethodChannel('tinta/native_ios_glass_switch_$id');
            _channel = ch;
            ch.setMethodCallHandler((call) async {
              if (call.method == 'onChanged' && call.arguments is bool) {
                widget.onChanged?.call(call.arguments as bool);
              }
            });
          },
        ),
      ),
    );
  }
}

/// Native SwiftUI iOS `Slider` (`"tinta/native_ios_glass_slider"`).
class NativeIosGlassSlider extends StatefulWidget {
  final Key? sliderKey;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;
  final Color? activeColor;

  const NativeIosGlassSlider({
    super.key,
    this.sliderKey,
    required this.value,
    this.min = 0.0,
    this.max = 1.0,
    this.divisions,
    required this.onChanged,
    this.onChangeEnd,
    this.activeColor,
  });

  @override
  State<NativeIosGlassSlider> createState() => _NativeIosGlassSliderState();
}

class _NativeIosGlassSliderState extends State<NativeIosGlassSlider> {
  MethodChannel? _channel;
  late ThemeData _theme;

  Map<String, dynamic> _buildParams() {
    final isDark = _theme.brightness == Brightness.dark;
    final accent = widget.activeColor ?? _theme.colorScheme.primary;
    return <String, dynamic>{
      'value': widget.value.clamp(widget.min, widget.max).toDouble(),
      'min': widget.min,
      'max': widget.max,
      'divisions': widget.divisions,
      'enabled': widget.onChanged != null,
      'accentColor': accent.toARGB32(),
      'isDark': isDark,
    };
  }

  @override
  void didUpdateWidget(covariant NativeIosGlassSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    _channel?.invokeMethod<void>('update', _buildParams()).catchError((_) {});
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _theme = Theme.of(context);
    if (!NativeIosLiquidGlassSurface.shouldUseNativeView) {
      return CupertinoSlider(
        key: widget.sliderKey,
        value: widget.value.clamp(widget.min, widget.max),
        min: widget.min,
        max: widget.max,
        divisions: widget.divisions,
        activeColor: widget.activeColor ?? _theme.colorScheme.primary,
        onChanged: widget.onChanged,
        onChangeEnd: widget.onChangeEnd,
      );
    }

    return _boundedUiKitView(
      explicitHeight: 38,
      defaultWidth: 240,
      defaultHeight: 38,
      child: NativeIosPlatformViewGuard(
        placeholder: const SizedBox.expand(),
        child: UiKitView(
          key: widget.sliderKey,
          viewType: 'tinta/native_ios_glass_slider',
          creationParams: _buildParams(),
          creationParamsCodec: const StandardMessageCodec(),
          gestureRecognizers: _iosSwitchGestureRecognizers,
          onPlatformViewCreated: (int id) {
            final ch = MethodChannel('tinta/native_ios_glass_slider_$id');
            _channel = ch;
            ch.setMethodCallHandler((call) async {
              if (call.method == 'onChanged' && call.arguments is num) {
                widget.onChanged?.call((call.arguments as num).toDouble());
              } else if (call.method == 'onChangeEnd' && call.arguments is num) {
                widget.onChangeEnd?.call((call.arguments as num).toDouble());
              }
            });
          },
        ),
      ),
    );
  }
}
