import 'dart:math';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../data/models/models.dart';
import '../features/home/home_picks.dart';
import 'channel_card.dart';
import 'common.dart';
import 'pill_button.dart';
import 'smart_image.dart';

/// The large picture at the top of a page, with what it is and what to do about it.
///
/// Home has one for what comes next, and a film's or a series' page opens with its
/// own. The picture runs out into the page instead of ending at an edge.
class HeroPanel extends StatelessWidget {
  const HeroPanel({
    super.key,
    required this.compact,
    required this.title,
    required this.image,
    required this.actions,
    this.backdrop = '',
    this.lead,
    this.details = const [],
    this.topInset = 0,
  });

  final bool compact;
  final String title;

  /// The poster, and a wide picture when the provider has one.
  final String image;
  final String backdrop;

  /// A few words over the title.
  final String? lead;

  /// What goes between the title and the buttons, each with its own spacing.
  final List<Widget> details;

  /// The buttons, the main one first. On a phone that one takes the room left.
  final List<Widget> actions;

  /// Room kept clear above the words for the window buttons drawn on the picture.
  final double topInset;

  @override
  Widget build(BuildContext context) => compact ? _phone(context) : _window(context);

  /// [picture] under the [shade] its words are read on, fading out into the page.
  ///
  /// The two fade themselves rather than to a colour, which would show against a
  /// theme that has a picture behind it.
  static Widget _scene(
    Widget picture, {
    required Gradient shade,
    required List<double> stops,
  }) =>
      ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) => LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [Colors.white, Colors.white, Colors.transparent],
          stops: stops,
        ).createShader(bounds),
        child: Stack(
          fit: StackFit.expand,
          children: [picture, DecoratedBox(decoration: BoxDecoration(gradient: shade))],
        ),
      );

  Widget _phone(BuildContext context) {
    final palette = context.palette;
    final wide = backdrop.isNotEmpty;
    return SizedBox(
      height: 420,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(
            child: _scene(
              SmartImage(path: wide ? backdrop : image, fallbackText: title, borderRadius: 0),
              stops: const [0, 0.5, 1],
              shade: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.transparent, palette.ground.withValues(alpha: 0.85)],
                stops: const [0.3, 0.75],
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 8,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ..._words(size: title.length > 22 ? 32 : 40),
                const SizedBox(height: 16),
                Row(
                  children: [
                    for (final (index, action) in actions.indexed) ...[
                      if (index > 0) const SizedBox(width: 10),
                      if (index == 0) Expanded(child: action) else action,
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _window(BuildContext context) {
    final palette = context.palette;
    return SizedBox(
      height: textRoom(context, 312) + topInset,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(
            child: _scene(
              _scenery(),
              stops: const [0, 0.6, 1],
              shade: LinearGradient(
                colors: [
                  palette.ground.withValues(alpha: 0.94),
                  palette.ground.withValues(alpha: 0.7),
                  palette.ground.withValues(alpha: 0),
                ],
                stops: const [0, 0.36, 0.66],
              ),
            ),
          ),
          // The poster itself, whole, where there is no wide picture to look at.
          if (backdrop.isEmpty && image.isNotEmpty)
            Positioned(
              right: 72,
              top: topInset + 10,
              bottom: 18,
              child: ExcludeSemantics(
                child: AspectRatio(
                  aspectRatio: 2 / 3,
                  child: SmartImage(path: image, fallbackText: title, borderRadius: 10),
                ),
              ),
            ),
          Positioned(
            left: 36,
            top: topInset,
            bottom: 8,
            // Larger lettering is given a wider column, so that the buttons stay on
            // one line.
            width: min(textRoom(context, 520), MediaQuery.sizeOf(context).width * 0.66),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // A long title is given the room a short one leaves empty.
                ..._words(size: title.length > 22 ? 40 : 60),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: actions,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The provider's wide picture, or the poster blurred into a wash of its
  /// colours: stretched over the width it would be a strip out of its middle.
  Widget _scenery() {
    if (backdrop.isNotEmpty) {
      return SmartImage(path: backdrop, fallbackText: title, borderRadius: 0);
    }
    if (image.isEmpty) return const SizedBox.shrink();
    return ClipRect(
      child: ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: 48, sigmaY: 48),
        child: SmartImage(path: image, fallbackText: title, borderRadius: 0),
      ),
    );
  }

  List<Widget> _words({required double size}) => [
        if (lead case final lead?) ...[
          Text(
            lead,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
        ],
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white,
            fontSize: size,
            height: 1,
            letterSpacing: -size * 0.02,
            fontWeight: FontWeight.w900,
          ),
        ),
        ...details,
      ];
}

/// What it is about, in as many lines as the picture has room for.
class HeroPlot extends StatelessWidget {
  const HeroPlot(this.plot, {super.key, this.lines = 2});

  final String plot;
  final int lines;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Text(
          plot,
          maxLines: lines,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.87),
            fontSize: 15,
            height: 1.45,
            fontWeight: FontWeight.w500,
          ),
        ),
      );
}

/// How far the viewer got, and how much is left.
class HeroProgress extends StatelessWidget {
  const HeroProgress({super.key, required this.progress});

  final WatchProgress progress;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Row(
            children: [
              Expanded(child: ProgressLine(value: progress.percent, height: 5)),
              const SizedBox(width: 12),
              Text(
                timeLeft(progress),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      );
}

/// Year, length and the like, in one line under a title.
class FactLine extends StatelessWidget {
  const FactLine(this.facts, {super.key, this.quiet = false});

  final List<String> facts;

  /// For a second line, under the one that matters more.
  final bool quiet;

  @override
  Widget build(BuildContext context) => facts.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: EdgeInsets.only(top: quiet ? 3 : 10),
          child: Text(
            facts.join(', '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: quiet ? Colors.white70 : Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
}

/// The whole of what a film or a series is about, at a width that reads well.
class PlotText extends StatelessWidget {
  const PlotText(this.plot, {super.key});

  final String plot;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Text(
          plot,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.87),
            fontSize: 15,
            height: 1.5,
          ),
        ),
      );
}

class FavouriteButton extends StatelessWidget {
  const FavouriteButton({super.key, required this.on, required this.onPressed, this.size = 46});

  final bool on;
  final VoidCallback onPressed;
  final double size;

  @override
  Widget build(BuildContext context) => RoundButton(
        icon: on ? Icons.favorite : Icons.favorite_border,
        tooltip: on ? 'Remove from favourites' : 'Add to favourites',
        size: size,
        onPressed: onPressed,
      );
}
