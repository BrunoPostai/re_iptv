import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// The phone's four destinations: Home, Live, Movies and Series.
///
/// Tabs are built on first visit and kept alive afterwards, so opening the app
/// does not fetch the live, movie and series catalogues all at once.
class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.builders,
    this.initialIndex = 0,
  })  : assert(builders.length == 4),
        assert(initialIndex >= 0 && initialIndex < 4);

  final List<WidgetBuilder> builders;
  final int initialIndex;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late int _index = widget.initialIndex;
  late final List<Widget?> _pages =
      List<Widget?>.filled(widget.builders.length, null);

  Widget _page(int index) => _pages[index] ??= widget.builders[index](context);

  @override
  Widget build(BuildContext context) {
    // The visible tab is built here on first show; the others stay as empty
    // placeholders until their tab is chosen.
    final current = _page(_index);
    _pages[_index] = current;

    return Scaffold(
      backgroundColor: Colors.black,
      body: IndexedStack(
        index: _index,
        children: [
          for (var i = 0; i < widget.builders.length; i++)
            i == _index ? current : (_pages[i] ?? const SizedBox.shrink()),
        ],
      ),
      bottomNavigationBar: _ShellBar(
        index: _index,
        onSelected: (index) => setState(() {
          _index = index;
          _page(index);
        }),
      ),
    );
  }
}

class _ShellBar extends StatelessWidget {
  const _ShellBar({required this.index, required this.onSelected});

  final int index;
  final ValueChanged<int> onSelected;

  static const _items = <(IconData, String)>[
    (Icons.home_outlined, 'Home'),
    (Icons.live_tv_outlined, 'Live'),
    (Icons.movie_outlined, 'Movies'),
    (Icons.video_library_outlined, 'Series'),
  ];

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final safeBottom = MediaQuery.paddingOf(context).bottom;

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.panel,
        border: Border(top: BorderSide(color: AppColors.divider)),
      ),
      padding: EdgeInsets.only(bottom: safeBottom),
      child: SizedBox(
        height: 54,
        child: Row(
          children: [
            for (var i = 0; i < _items.length; i++)
              Expanded(
                child: InkWell(
                  onTap: () => onSelected(i),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _items[i].$1,
                        size: 20,
                        color: i == index ? palette.accent : AppColors.textMuted,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _items[i].$2,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: i == index ? FontWeight.w600 : FontWeight.w400,
                          color: i == index ? palette.accent : AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
