import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'tinta_liquid_glass.dart';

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
  if (code == Icons.menu_book_rounded.codePoint) return 'book';
  if (code == Icons.assignment_late_rounded.codePoint) return 'doc.text';
  if (code == Icons.inbox_rounded.codePoint) return 'tray';
  if (code == Icons.send_rounded.codePoint) return 'paperplane';
  if (code == Icons.sort_by_alpha_rounded.codePoint) return 'textformat.abc';
  if (code == Icons.trending_up_rounded.codePoint) return 'arrow.up.right';
  if (code == Icons.trending_down_rounded.codePoint) return 'arrow.down.right';
  return 'sparkles';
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

/// Native SwiftUI iOS 26 `GlassEffectContainer` floating tab bar
/// (`"tinta/native_ios_glass_tab_bar"`) with bidirectional `MethodChannel` sync.
class NativeIosGlassTabBar extends StatefulWidget {
  final int selectedIndex;
  final ValueChanged<int> onTabSelected;
  final List<NativeIosGlassTabItem> tabs;
  final double height;
  final bool isMinimalist;

  const NativeIosGlassTabBar({
    super.key,
    required this.selectedIndex,
    required this.onTabSelected,
    required this.tabs,
    this.height = 62.0,
    this.isMinimalist = false,
  });

  @override
  State<NativeIosGlassTabBar> createState() => _NativeIosGlassTabBarState();
}

Widget _boundedUiKitView({
  required double defaultWidth,
  required double defaultHeight,
  double? fixedWidth,
  double? fixedHeight,
  required Widget child,
}) {
  if (fixedWidth != null && fixedHeight != null) {
    return SizedBox(
      width: fixedWidth,
      height: fixedHeight,
      child: child,
    );
  }
  return LayoutBuilder(
    builder: (context, constraints) {
      final w = fixedWidth ??
          (constraints.hasBoundedWidth && constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : defaultWidth);
      final h = fixedHeight ??
          (constraints.hasBoundedHeight && constraints.maxHeight.isFinite
              ? constraints.maxHeight
              : defaultHeight);
      return SizedBox(width: w, height: h, child: child);
    },
  );
}

class _NativeIosGlassTabBarState extends State<NativeIosGlassTabBar> {
  MethodChannel? _channel;
  late ThemeData _theme;

  Map<String, dynamic> _buildParams() => <String, dynamic>{
        'selectedIndex': widget.selectedIndex,
        'accentColor': _theme.colorScheme.primary.toARGB32(),
        'isDark': _theme.brightness == Brightness.dark,
        'isMinimalist': widget.isMinimalist,
        'tabs': [for (final t in widget.tabs) t.toMap()],
      };

  @override
  void didUpdateWidget(covariant NativeIosGlassTabBar oldWidget) {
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
    final isDark = _theme.brightness == Brightness.dark;
    final scheme = _theme.colorScheme;

    if (!NativeIosLiquidGlassSurface.shouldUseNativeView) {
      return Container(
        height: widget.height,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(
          color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: (isDark ? Colors.white : Colors.black)
                .withValues(alpha: 0.16),
          ),
        ),
        child: Row(
          children: [
            for (int i = 0; i < widget.tabs.length; i++)
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => widget.onTabSelected(i),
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
                                  key: const ValueKey<String>(
                                    'bottom-nav-absences-dot',
                                  ),
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color:
                                        widget.tabs[i].badgeColor ?? Colors.red,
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
    }

    return _boundedUiKitView(
      defaultWidth: 320,
      defaultHeight: widget.height,
      fixedHeight: widget.height,
      child: UiKitView(
        viewType: 'tinta/native_ios_glass_tab_bar',
        creationParams: _buildParams(),
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: (int id) {
          final ch = MethodChannel('tinta/native_ios_glass_tab_bar_$id');
          _channel = ch;
          ch.setMethodCallHandler((call) async {
            if (call.method == 'onTabSelected' && call.arguments is int) {
              widget.onTabSelected(call.arguments as int);
            }
          });
          // Re-sync current tabs/theme immediately in case Flutter rebuilt
          // while the native UiKitView was being instantiated.
          ch.invokeMethod<void>('update', _buildParams()).catchError((_) {});
        },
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

  const NativeIosGlassSegmentedBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    required this.items,
    this.height = 42.0,
    this.fontSize = 12.0,
    this.isCapsuleTrack = false,
  });

  @override
  State<NativeIosGlassSegmentedBar> createState() =>
      _NativeIosGlassSegmentedBarState();
}

class _NativeIosGlassSegmentedBarState
    extends State<NativeIosGlassSegmentedBar> {
  MethodChannel? _channel;
  late ThemeData _theme;

  Map<String, dynamic> _buildParams() => <String, dynamic>{
        'selectedIndex': widget.selectedIndex,
        'accentColor': _theme.colorScheme.primary.toARGB32(),
        'isDark': _theme.brightness == Brightness.dark,
        'fontSize': widget.fontSize,
        'isCapsuleTrack': widget.isCapsuleTrack,
        'items': [for (final item in widget.items) item.toMap()],
      };

  @override
  void didUpdateWidget(covariant NativeIosGlassSegmentedBar oldWidget) {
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
    final isDark = _theme.brightness == Brightness.dark;
    final scheme = _theme.colorScheme;

    if (!NativeIosLiquidGlassSurface.shouldUseNativeView) {
      return Container(
        height: widget.height,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: (isDark ? Colors.white : Colors.black)
                .withValues(alpha: 0.14),
          ),
        ),
        child: Row(
          children: [
            for (int i = 0; i < widget.items.length; i++)
              Expanded(
                child: InkWell(
                  key: widget.items[i].key,
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => widget.onSelected(i),
                  child: Container(
                    decoration: BoxDecoration(
                      color: i == widget.selectedIndex
                          ? scheme.primary.withValues(alpha: 0.18)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: widget.items[i].subLabel != null &&
                              widget.items[i].subLabel!.isNotEmpty
                          ? Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  widget.items[i].label,
                                  style: TextStyle(
                                    fontSize: widget.fontSize,
                                    fontWeight: i == widget.selectedIndex
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                    color: i == widget.selectedIndex
                                        ? scheme.primary
                                        : scheme.onSurface,
                                  ),
                                ),
                                Text(
                                  widget.items[i].subLabel!,
                                  style: TextStyle(
                                    fontSize: (widget.fontSize - 1.5)
                                        .clamp(9.0, 12.0),
                                    color: scheme.onSurface
                                        .withValues(alpha: 0.72),
                                  ),
                                ),
                              ],
                            )
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (widget.items[i].fallbackIcon != null) ...[
                                  Icon(
                                    widget.items[i].fallbackIcon,
                                    size: 14,
                                    color: i == widget.selectedIndex
                                        ? scheme.primary
                                        : scheme.onSurface,
                                  ),
                                  if (widget.items[i].label.isNotEmpty)
                                    const SizedBox(width: 4),
                                ],
                                if (widget.items[i].label.isNotEmpty)
                                  Text(
                                    widget.items[i].label,
                                    style: TextStyle(
                                      fontSize: widget.fontSize,
                                      fontWeight: i == widget.selectedIndex
                                          ? FontWeight.w800
                                          : FontWeight.w600,
                                      color: i == widget.selectedIndex
                                          ? scheme.primary
                                          : scheme.onSurface,
                                    ),
                                  ),
                              ],
                            ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    return _boundedUiKitView(
      defaultWidth: 320,
      defaultHeight: widget.height,
      fixedHeight: widget.height,
      child: UiKitView(
        viewType: 'tinta/native_ios_glass_segmented_bar',
        creationParams: _buildParams(),
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: (int id) {
          final ch =
              MethodChannel('tinta/native_ios_glass_segmented_bar_$id');
          _channel = ch;
          ch.setMethodCallHandler((call) async {
            if (call.method == 'onSegmentSelected' && call.arguments is int) {
              widget.onSelected(call.arguments as int);
            }
          });
          // Re-sync current segments/theme immediately in case Flutter rebuilt
          // while the native UiKitView was being instantiated.
          ch.invokeMethod<void>('update', _buildParams()).catchError((_) {});
        },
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
      'badgeCount': widget.badgeCount,
      'fontSize': widget.fontSize,
      'iconSize': widget.iconSize,
    };
  }

  @override
  void didUpdateWidget(covariant NativeIosGlassButton oldWidget) {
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
    final isDark = _theme.brightness == Brightness.dark;
    final fg = widget.foregroundColor ?? _theme.colorScheme.onSurface;

    if (!NativeIosLiquidGlassSurface.shouldUseNativeView) {
      return SizedBox(
        width: widget.width,
        height: widget.height,
        child: Material(
          color: (widget.tintColor ?? (isDark ? Colors.white : Colors.black))
              .withValues(alpha: 0.12),
          shape: widget.shape == NativeIosGlassButtonShape.circle
              ? const CircleBorder()
              : RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(
                    widget.shape == NativeIosGlassButtonShape.capsule
                        ? 999
                        : widget.cornerRadius,
                  ),
                ),
          child: InkWell(
            customBorder: widget.shape == NativeIosGlassButtonShape.circle
                ? const CircleBorder()
                : RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(
                      widget.shape == NativeIosGlassButtonShape.capsule
                          ? 999
                          : widget.cornerRadius,
                    ),
                  ),
            onTap: widget.onTap,
            child: Center(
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
      defaultWidth: resolvedDefaultWidth,
      defaultHeight: resolvedHeight,
      fixedWidth: widget.width,
      fixedHeight: widget.height,
      child: UiKitView(
        viewType: 'tinta/native_ios_glass_button',
        creationParams: _buildParams(),
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: (int id) {
          final ch = MethodChannel('tinta/native_ios_glass_button_$id');
          _channel = ch;
          ch.setMethodCallHandler((call) async {
            if (call.method == 'onTap') {
              widget.onTap?.call();
            }
          });
          ch.invokeMethod<void>('update', _buildParams()).catchError((_) {});
        },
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
      child: UiKitView(
        viewType: 'tinta/native_ios_glass_switch',
        creationParams: _buildParams(),
        creationParamsCodec: const StandardMessageCodec(),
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
      defaultWidth: 240,
      defaultHeight: 38,
      fixedHeight: 38,
      child: UiKitView(
        key: widget.sliderKey,
        viewType: 'tinta/native_ios_glass_slider',
        creationParams: _buildParams(),
        creationParamsCodec: const StandardMessageCodec(),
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
    );
  }
}

/// Genuine native iOS SwiftUI Liquid Glass floating bottom tab bar backed by
/// `ios/Runner/NativeGlassTabBar.swift` (`"native_ios_glass_tab_bar"`), strictly
/// height-constrained inside `SizedBox(height: 68)` so it never stretches
/// vertically and syncs `selectedIndex` bidirectionally via `MethodChannel`.
class NativeGlassTabBar extends StatefulWidget {
  final int selectedIndex;
  final ValueChanged<int> onTabSelected;
  final List<String> titles;
  final bool hasAbsencesBadge;
  final Color? absencesBadgeColor;

  const NativeGlassTabBar({
    super.key,
    required this.selectedIndex,
    required this.onTabSelected,
    this.titles = const <String>[
      'Főoldal',
      'Jegyek',
      'Órarend',
      'Hiányzások',
    ],
    this.hasAbsencesBadge = false,
    this.absencesBadgeColor,
  });

  @override
  State<NativeGlassTabBar> createState() => _NativeGlassTabBarState();
}

class _NativeGlassTabBarState extends State<NativeGlassTabBar> {
  MethodChannel? _channel;
  ThemeData? _theme;
  int? _lastSyncedAccentArgb;
  bool? _lastSyncedIsDark;

  Map<String, dynamic> _buildParams(ThemeData theme) => <String, dynamic>{
        'selectedIndex': widget.selectedIndex,
        'accentColor': theme.colorScheme.primary.toARGB32(),
        'isDark': theme.brightness == Brightness.dark,
        'hasAbsencesBadge': widget.hasAbsencesBadge,
        'absencesBadgeColor':
            (widget.absencesBadgeColor ?? Colors.red).toARGB32(),
        'titles': widget.titles,
      };

  void _syncToNative(ThemeData theme) {
    _lastSyncedAccentArgb = theme.colorScheme.primary.toARGB32();
    _lastSyncedIsDark = theme.brightness == Brightness.dark;
    _channel
        ?.invokeMethod<void>('update', _buildParams(theme))
        .catchError((_) {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final theme = Theme.of(context);
    _theme = theme;
    final accentArgb = theme.colorScheme.primary.toARGB32();
    final isDark = theme.brightness == Brightness.dark;
    if (_channel != null &&
        (_lastSyncedAccentArgb != accentArgb || _lastSyncedIsDark != isDark)) {
      _syncToNative(theme);
    }
  }

  @override
  void didUpdateWidget(covariant NativeGlassTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final theme = _theme;
    if (theme != null && _channel != null) {
      _syncToNative(theme);
    }
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  IconData _fallbackIconFor(int index) {
    switch (index) {
      case 0:
        return Icons.home_rounded;
      case 1:
        return Icons.star_rounded;
      case 2:
        return Icons.calendar_month_rounded;
      default:
        return Icons.schedule_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    _theme = theme;
    final isDark = theme.brightness == Brightness.dark;
    final scheme = theme.colorScheme;

    if (!NativeIosLiquidGlassSurface.shouldUseNativeView) {
      return SizedBox(
        height: 68,
        child: Container(
          height: 64,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: BoxDecoration(
            color:
                (isDark ? Colors.white : Colors.black).withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: (isDark ? Colors.white : Colors.black)
                  .withValues(alpha: 0.16),
            ),
          ),
          child: Row(
            children: [
              for (int i = 0; i < widget.titles.length; i++)
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => widget.onTabSelected(i),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Icon(
                                _fallbackIconFor(i),
                                size: 22,
                                color: i == widget.selectedIndex
                                    ? scheme.primary
                                    : scheme.onSurface.withValues(alpha: 0.72),
                              ),
                              if (i == 3 && widget.hasAbsencesBadge)
                                Positioned(
                                  top: -2,
                                  right: -4,
                                  child: Container(
                                    key: const ValueKey<String>(
                                      'bottom-nav-absences-dot',
                                    ),
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      color: widget.absencesBadgeColor ??
                                          Colors.red,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          Text(
                            widget.titles[i],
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
        ),
      );
    }

    _lastSyncedAccentArgb = scheme.primary.toARGB32();
    _lastSyncedIsDark = isDark;

    return SizedBox(
      height: 68,
      child: UiKitView(
        viewType: 'native_ios_glass_tab_bar',
        creationParams: _buildParams(theme),
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: (int id) {
          final ch = MethodChannel('native_ios_glass_tab_bar_$id');
          _channel = ch;
          ch.setMethodCallHandler((call) async {
            if (call.method == 'onTabSelected' && call.arguments is int) {
              widget.onTabSelected(call.arguments as int);
            }
          });
        },
      ),
    );
  }
}
