import 'package:flutter_code_agent/_core/design/app_colors.dart';
import 'package:flutter_code_agent/_core/design/app_theme.dart';
import 'package:flutter_code_agent/_core/utils/global_rect.dart';
import 'package:flutter_code_agent/_core/widget/app_menu.dart';
import 'package:material_ui/material_ui.dart';

/// Emphasis of a [SelectorChip] or an [AppMenuItem].
enum AppTone {
  /// Regular look.
  neutral,

  /// Needs attention, e.g. Accept edits / Auto.
  warn,

  /// Dangerous, e.g. Bypass permissions.
  danger,
}

/// {@template selector_chip}
/// A 28 px pill (radius `AppRadius.medium`) that shows the current choice (agent, model, mode, …).
///
/// With [sections] it opens an [AppMenu] under (or above) itself on tap and
/// reports the picked value through [onSelected]; without them it is a plain
/// button that calls [onPressed].
/// {@endtemplate}
class SelectorChip<T> extends StatefulWidget {
  /// {@macro selector_chip}
  const SelectorChip({
    required this.label,
    this.icon,
    this.tone = AppTone.neutral,
    this.tooltip,
    this.sections,
    this.onSelected,
    this.onPressed,
    this.menuWidth = 320,
    this.searchable = false,
    this.footerBuilder,
    super.key,
  });

  /// Text of the chip.
  final String label;

  /// Optional leading icon.
  final IconData? icon;

  /// Colors the chip: [AppTone.warn] and [AppTone.danger] use the soft/strong
  /// pairs of the palette.
  final AppTone tone;

  /// Hover hint.
  final String? tooltip;

  /// Menu sections. When `null`, empty or without any item the chip does not
  /// open a menu.
  final List<AppMenuSection<T>>? sections;

  /// Called with the value the user picked from the menu.
  final ValueChanged<T>? onSelected;

  /// Called on tap when there is no menu ([sections] is `null` or has no items).
  final VoidCallback? onPressed;

  /// Width of the menu.
  final double menuWidth;

  /// The menu has a search field (see [showAppMenu]).
  final bool searchable;

  /// Interactive content under the rows of the menu (see [showAppMenu]).
  final AppMenuFooterBuilder<T>? footerBuilder;

  @override
  State<SelectorChip<T>> createState() => SelectorChipState<T>();
}

/// The state of a [SelectorChip].
class SelectorChipState<T> extends State<SelectorChip<T>> {
  bool _isOpen = false;

  /// The sections, when they hold something to pick.
  List<AppMenuSection<T>>? get _menu => switch (widget.sections) {
    final sections? when sections.any((section) => section.items.isNotEmpty) => sections,
    _ => null,
  };

  /// Opens the menu as a tap does; does nothing without one, or while it is open.
  Future<void> open() async {
    final sections = _menu;
    if (sections == null || _isOpen) return;
    final box = context.findRenderObject()! as RenderBox;
    _isOpen = true;
    final picked = await showAppMenu<T>(
      context: context,
      anchor: box.globalRect,
      sections: sections,
      width: widget.menuWidth,
      searchable: widget.searchable,
      footerBuilder: widget.footerBuilder,
    );
    _isOpen = false;
    if (picked != null) widget.onSelected?.call(picked);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final (background, foreground) = switch (widget.tone) {
      AppTone.neutral => (colors.surface, colors.text),
      AppTone.warn => (colors.warnSoft, colors.warn),
      AppTone.danger => (colors.dangerSoft, colors.danger),
    };
    final icon = widget.icon;
    final menu = _menu;
    final radius = BorderRadius.circular(AppRadius.medium);
    final textStyle = Theme.of(context).textTheme.bodyMedium!
        .copyWith(color: foreground, fontSize: 12, height: 16 / 12, fontWeight: FontWeight.w500);

    Widget chip = DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: radius,
        border: widget.tone == AppTone.neutral ? Border.all(color: colors.border) : null,
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: menu != null ? open : widget.onPressed,
          child: SizedBox(
            height: 28,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (icon != null) ...<Widget>[
                    Icon(icon, size: 14, color: foreground),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(
                      widget.label,
                      style: textStyle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (menu != null) ...<Widget>[
                    const SizedBox(width: 4),
                    Icon(Icons.arrow_drop_down, size: 16, color: foreground),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (widget.tooltip case final tooltip?) chip = Tooltip(message: tooltip, child: chip);
    return chip;
  }
}
