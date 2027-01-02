import 'package:flutter/material.dart';

import '../blocs/content_bloc.dart';
import '../core/theme/app_theme.dart';

/// Every category with how much is in it, for when the chips are not enough.
class CategoryDrawer extends StatelessWidget {
  const CategoryDrawer({
    super.key,
    required this.rows,
    required this.selectedId,
    required this.onSelected,
    required this.isHidden,
  });

  final List<CategoryRow> rows;
  final String selectedId;
  final ValueChanged<String> onSelected;
  final bool Function(String id) isHidden;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Drawer(
      backgroundColor: palette.ground,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 18, 20, 10),
              child: Text(
                'Categories',
                style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900),
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 16),
                itemCount: rows.length,
                itemBuilder: (context, index) => _row(context, rows[index]),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, CategoryRow row) {
    final palette = context.palette;
    final selected = row.id == selectedId;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? Colors.white : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            Navigator.pop(context);
            onSelected(row.id);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    row.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: selected ? palette.ground : Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (isHidden(row.id))
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Icon(
                      Icons.lock_outline,
                      size: 16,
                      color: selected ? palette.ground : palette.muted,
                    ),
                  ),
                const SizedBox(width: 10),
                Text(
                  '${row.count}',
                  style: TextStyle(
                    color: selected ? palette.ground : palette.muted,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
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
