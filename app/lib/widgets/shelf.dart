import 'package:flutter/material.dart';

import '../core/platform/platform_window.dart';
import '../core/theme/app_theme.dart';

/// A titled row of cards that scrolls sideways.
///
/// A finger drags it. A mouse wheel does not turn sideways, so on the desktop
/// the heading carries a pair of arrows, shown only when there is more to see.
class Shelf extends StatefulWidget {
  const Shelf({
    super.key,
    required this.title,
    required this.height,
    required this.itemCount,
    required this.itemBuilder,
    this.gap = 14,
    this.inset = 16,
    this.titleSize = 19,
    this.onSeeAll,
  });

  final String title;
  final double height;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final double gap;

  /// Space before the first card and after the last; cards scroll through it.
  final double inset;
  final double titleSize;

  /// Opens everything the shelf is a part of, when there is such a place.
  final VoidCallback? onSeeAll;

  @override
  State<Shelf> createState() => _ShelfState();
}

class _ShelfState extends State<Shelf> {
  final ScrollController _controller = ScrollController();
  bool _before = false;
  bool _after = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _measure(ScrollMetrics metrics) {
    final before = metrics.pixels > 1;
    final after = metrics.pixels < metrics.maxScrollExtent - 1;
    if (before == _before && after == _after) return;
    // Metrics arrive while the row is being laid out.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _before = before;
        _after = after;
      });
    });
  }

  void _page(int direction) {
    final position = _controller.position;
    _controller.animateTo(
      (position.pixels + direction * position.viewportDimension * 0.8)
          .clamp(0.0, position.maxScrollExtent),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final arrows = PlatformWindow.isDesktop && (_before || _after);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: widget.inset),
          child: SizedBox(
            height: 32,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: widget.titleSize,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (widget.onSeeAll != null)
                  TextButton(
                    onPressed: widget.onSeeAll,
                    style: TextButton.styleFrom(
                      foregroundColor: context.palette.muted,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    child: const Text(
                      'See all',
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                if (arrows) ...[
                  _Arrow(
                    icon: Icons.chevron_left,
                    tooltip: 'Earlier in ${widget.title}',
                    onPressed: _before ? () => _page(-1) : null,
                  ),
                  _Arrow(
                    icon: Icons.chevron_right,
                    tooltip: 'More in ${widget.title}',
                    onPressed: _after ? () => _page(1) : null,
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: widget.height,
          child: NotificationListener<ScrollMetricsNotification>(
            onNotification: (notification) {
              _measure(notification.metrics);
              return false;
            },
            child: NotificationListener<ScrollUpdateNotification>(
              onNotification: (notification) {
                _measure(notification.metrics);
                return false;
              },
              child: ListView.separated(
                controller: _controller,
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: widget.inset),
                itemCount: widget.itemCount,
                separatorBuilder: (_, __) => SizedBox(width: widget.gap),
                itemBuilder: widget.itemBuilder,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Arrow extends StatelessWidget {
  const _Arrow({required this.icon, required this.tooltip, required this.onPressed});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 36, height: 32),
        icon: Icon(icon, size: 24),
        color: Colors.white,
        disabledColor: Colors.white24,
      );
}
