import 'package:flutter/material.dart';

import '../blocs/content_bloc.dart';
import '../core/platform/window_class.dart';
import '../core/theme/app_theme.dart';

/// The categories a window has room for, in one line, and a button for the rest.
///
/// Providers file channels under anything from five categories to several
/// hundred. Chips suit the first few; "All categories" opens the full list. The
/// chosen one is always among the chips, wherever it was picked.
///
/// A phone has room for two or three, so there the line scrolls instead.
class CategoryChips extends StatelessWidget {
  const CategoryChips({
    super.key,
    required this.rows,
    required this.selectedId,
    required this.onSelected,
    required this.onMore,
    required this.isHidden,
  });

  final List<CategoryRow> rows;
  final String selectedId;
  final ValueChanged<String> onSelected;
  final VoidCallback onMore;
  final bool Function(String id) isHidden;

  /// How many a line that scrolls holds before the full list is the quicker way.
  static const _scrolled = 15;
  static const _gap = 8.0;
  static const _maxWidth = 180.0;
  static const _more = 'All categories';
  static const _style = TextStyle(
    fontFamily: AppTheme.fontFamily,
    fontSize: 14,
    fontWeight: FontWeight.w700,
  );

  @override
  Widget build(BuildContext context) =>
      WindowClass.of(context).isCompact ? _scrolling(context) : _fitted(context);

  Widget _scrolling(BuildContext context) {
    final shown = rows.take(_scrolled).toList();
    final at = rows.indexWhere((row) => row.id == selectedId);
    // Picked from the full list: put where the eye is, at the front.
    if (at >= _scrolled) shown.insert(0, rows[at]);
    return SizedBox(
      height: 38,
      child: ListView(
        // Starts over at the front when the one put there changes.
        key: ValueKey(at >= _scrolled ? selectedId : ''),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          for (final row in shown)
            Padding(
              padding: const EdgeInsets.only(right: _gap),
              child: _chipOf(row),
            ),
          if (shown.length < rows.length)
            PillChip(label: _more, outlined: true, onTap: onMore),
        ],
      ),
    );
  }

  Widget _chipOf(CategoryRow row) => PillChip(
        label: row.name,
        locked: isHidden(row.id),
        selected: row.id == selectedId,
        onTap: () => onSelected(row.id),
      );

  Widget _fitted(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    double widthOf(String label) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: _style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final width = painter.width + 33;
      painter.dispose();
      return width > _maxWidth ? _maxWidth : width;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        var room = constraints.maxWidth - widthOf(_more) - _gap;
        CategoryRow? selected;
        for (final row in rows) {
          if (row.id == selectedId) selected = row;
        }
        if (selected != null) room -= widthOf(selected.name) + _gap;
        final shown = <CategoryRow>[];
        for (final row in rows) {
          if (row.id == selectedId) {
            shown.add(row);
            continue;
          }
          final width = widthOf(row.name) + _gap;
          if (width > room) break;
          room -= width;
          shown.add(row);
        }
        if (selected != null && !shown.contains(selected)) shown.add(selected);

        return SizedBox(
          height: 38,
          child: Row(
            children: [
              for (final row in shown)
                Padding(
                  padding: const EdgeInsets.only(right: _gap),
                  child: _chipOf(row),
                ),
              if (shown.length < rows.length)
                Flexible(child: PillChip(label: _more, outlined: true, onTap: onMore)),
            ],
          ),
        );
      },
    );
  }
}

/// One choice in a line of them; white when it is the one made.
class PillChip extends StatelessWidget {
  const PillChip({
    super.key,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.locked = false,
    this.outlined = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool selected;
  final bool locked;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected
            ? Colors.white
            : outlined
                ? Colors.transparent
                : palette.surface,
        shape: StadiumBorder(
          side: outlined ? BorderSide(color: palette.surfaceRaised, width: 1.5) : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(maxWidth: CategoryChips._maxWidth),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: CategoryChips._style.copyWith(
                  color: selected
                      ? palette.ground
                      : locked
                          ? palette.muted
                          : Colors.white,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
