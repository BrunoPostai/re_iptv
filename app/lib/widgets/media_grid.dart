import 'package:flutter/material.dart';

import '../core/utils/formatters.dart';
import '../core/platform/platform_window.dart';
import '../core/platform/window_class.dart';
import '../core/theme/app_theme.dart';
import 'channel_card.dart';
import 'common.dart';
import 'smart_image.dart';

/// Posters in rows, as many across as the width holds. Only those on screen are
/// built: a provider lists films by the ten thousand.
class PosterGrid extends StatelessWidget {
  const PosterGrid({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    required this.padding,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final gap = WindowClass.of(context).isCompact ? 12.0 : 18.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final room = constraints.maxWidth - padding.horizontal;
        final across = ((room + gap) / (PosterCard.widthIn(context) + gap)).ceil().clamp(2, 24);
        final width = (room - gap * (across - 1)) / across;
        return GridView.builder(
          padding: padding,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: across,
            mainAxisExtent: PosterCard.heightFor(context, width),
            mainAxisSpacing: gap,
            crossAxisSpacing: gap,
          ),
          itemCount: itemCount,
          itemBuilder: itemBuilder,
        );
      },
    );
  }
}

/// A film or a series: its poster, and its name under it.
class PosterCard extends StatefulWidget {
  const PosterCard({
    super.key,
    required this.title,
    required this.image,
    required this.onTap,
    this.detail,
    this.favorite = false,
    this.onToggleFavorite,
    this.progress,
    this.watched = false,
  });

  /// How wide a shelf draws one, and the least a grid does.
  static double widthIn(BuildContext context) =>
      WindowClass.of(context).isCompact ? 112 : 124;

  /// How tall one is at [width], with its words.
  static double heightFor(BuildContext context, double width) =>
      width * 1.5 + textRoom(context, 42);

  final String title;
  final String image;
  final VoidCallback onTap;

  /// A short line under the name, which then keeps to one line itself.
  final String? detail;
  final bool favorite;
  final VoidCallback? onToggleFavorite;
  final double? progress;
  final bool watched;

  /// `2026, rated 4.1`, from whatever of the two the provider gives.
  static String detailOf(String releaseDate, double rating) => [
        if (yearOf(releaseDate) case final year?) year,
        if (rating > 0) 'rated ${rating.toStringAsFixed(1)}',
      ].join(', ');

  @override
  State<PosterCard> createState() => _PosterCardState();
}

class _PosterCardState extends State<PosterCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final detail = widget.detail ?? '';
    final progress = widget.progress ?? 0;
    // A finger cannot hover, so there the heart is always out.
    final heart = widget.onToggleFavorite != null &&
        (widget.favorite || _hovered || PlatformWindow.isMobile);
    return Semantics(
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: widget.onTap,
          onHover: (value) => setState(() => _hovered = value),
          borderRadius: BorderRadius.circular(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Container(
                  foregroundDecoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: _hovered ? Border.all(color: Colors.white, width: 3) : null,
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      SmartImage(path: widget.image, fallbackText: widget.title, borderRadius: 8),
                      if (heart)
                        Positioned(
                          right: 2,
                          top: 2,
                          child: _Heart(on: widget.favorite, onPressed: widget.onToggleFavorite!),
                        ),
                      if (widget.watched)
                        Positioned(
                          right: 8,
                          bottom: progress > 0 ? 18 : 8,
                          child: const Icon(
                            Icons.check_circle,
                            size: 18,
                            color: Colors.white,
                            shadows: [Shadow(blurRadius: 6)],
                            semanticLabel: 'Watched',
                          ),
                        ),
                      if (progress > 0)
                        Positioned(
                          left: 8,
                          right: 8,
                          bottom: 8,
                          child: ProgressLine(value: progress),
                        ),
                    ],
                  ),
                ),
              ),
              SizedBox(
                height: textRoom(context, 42),
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.title,
                        maxLines: detail.isEmpty ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          height: 1.25,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (detail.isNotEmpty)
                        Text(
                          detail,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.palette.muted,
                            fontSize: 12,
                            height: 1.35,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Heart extends StatelessWidget {
  const _Heart({required this.on, required this.onPressed});

  final bool on;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: on ? 'Remove from favourites' : 'Add to favourites',
        onPressed: onPressed,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 40, height: 40),
        icon: Container(
          width: 28,
          height: 28,
          decoration: const BoxDecoration(color: Color(0x99000000), shape: BoxShape.circle),
          child: Icon(
            on ? Icons.favorite : Icons.favorite_border,
            size: 16,
            color: Colors.white,
          ),
        ),
      );
}
