import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/platform/window_class.dart';
import '../core/theme/app_theme.dart';
import '../core/utils/formatters.dart';
import 'pill_button.dart';
import 'shell_scope.dart';

/// [preferred] pixels, or the room actually available, whichever is smaller.
///
/// Several panels in this app were drawn at a fixed width on a desktop — a 430
/// pixel identity card, a 560 pixel dialog — and a fixed width wider than the
/// screen is an overflow. [inset] is what the surroundings already spend on
/// padding.
double fitWidth(BuildContext context, double preferred, {double inset = 32}) =>
    math.min(preferred, MediaQuery.sizeOf(context).width - inset);

/// [pixels] grown with the viewer's text size, for a box whose height has to be
/// fixed around words.
double textRoom(BuildContext context, double pixels) =>
    pixels * (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1.0, 2.0);

/// Paints the configured background image behind a screen, with a dark scrim so
/// that foreground content stays readable on any artwork.
class AppBackground extends StatelessWidget {
  const AppBackground({
    super.key,
    required this.image,
    required this.child,
    this.scrim = 0.45,
  });

  final String image;
  final Widget child;
  final double scrim;

  @override
  Widget build(BuildContext context) {
    // A theme that names no picture is a flat one, not one whose picture is lost.
    final flat = image.isEmpty;
    final provider = resolveImage(image);
    // Android 15 and later draw the app edge to edge, so the navigation bar sits
    // over the bottom of the page instead of below it. The artwork still wants
    // to reach the edge; the content on top of it must not.
    //
    // The padding is always there, even at zero. The keyboard takes the bottom
    // inset away as it opens, and swapping this wrapper for the child directly
    // would rebuild the screen underneath — which closed the keyboard the search
    // field had just opened.
    final safe = MediaQuery.paddingOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: flat ? context.palette.ground : const Color(0xFF04080F),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (flat)
            const SizedBox.shrink()
          else if (provider != null)
            Image(
              image: provider,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const _FallbackArtwork(),
            )
          else
            const _FallbackArtwork(),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  for (final alpha in flat ? const [0.0, 0.0] : [scrim + 0.15, scrim * 0.5, scrim + 0.15])
                    Colors.black.withValues(alpha: alpha),
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.only(bottom: safe.bottom, left: safe.left, right: safe.right),
            child: child,
          ),
        ],
      ),
    );
  }
}

/// Used when a configured background cannot be loaded; keeps the dotted
/// world-map feel with a pure gradient.
class _FallbackArtwork extends StatelessWidget {
  const _FallbackArtwork();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment.topLeft,
          radius: 1.4,
          colors: [palette.panelAlt.withValues(alpha: 1), palette.panel.withValues(alpha: 1)],
        ),
      ),
    );
  }
}

/// The name of a screen ("Live TV", "Movies"…), the largest words on it.
class ScreenHeading extends StatelessWidget {
  const ScreenHeading({super.key, required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final size = WindowClass.of(context).isCompact ? 24.0 : 36.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white,
            fontSize: size,
            height: 1.1,
            letterSpacing: -size * 0.014,
            fontWeight: FontWeight.w900,
          ),
        ),
        if (subtitle != null)
          Text(
            subtitle!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: context.palette.muted, fontSize: 12),
          ),
      ],
    );
  }
}

/// The space a page keeps at its left edge: the side its headings, shelves and
/// grids line up on.
double pageInset(BuildContext context) => switch (WindowClass.of(context)) {
      WindowClass.expanded => 36,
      _ => 16,
    };

/// A heading inside a page.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800),
      );
}

/// A screen's heading, search box, controls and categories.
///
/// A window puts all but the categories on one line. A phone cannot: there the
/// controls ride with the heading and the search box takes the line below.
class ScreenHeader extends StatelessWidget {
  const ScreenHeader({
    super.key,
    required this.heading,
    this.search,
    this.controls = const [],
    this.chips,
  });

  final Widget heading;

  /// Built with a null width to fill the line on a phone, or a fixed one in a
  /// window; [SearchField] takes both.
  final Widget? search;

  /// Sort order, reload: these stay beside the heading when stacked, because they
  /// are pressed rather than read.
  final List<Widget> controls;

  /// The categories. Runs to the edges of a phone, where it scrolls.
  final Widget? chips;

  @override
  Widget build(BuildContext context) {
    final inset = pageInset(context);
    if (!WindowClass.of(context).isCompact) {
      return Padding(
        // The heading sits up beside the window buttons where there is nothing
        // else on their line.
        padding: EdgeInsets.fromLTRB(inset, ShellScope.of(context) ? 0 : 10, 20, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                heading,
                const SizedBox(width: 24),
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (search != null) Flexible(child: search!),
                      for (final control in controls) ...[const SizedBox(width: 8), control],
                    ],
                  ),
                ),
              ],
            ),
            if (chips != null) Padding(padding: const EdgeInsets.only(top: 16), child: chips),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: inset),
            child: Row(
              children: [
                Expanded(child: heading),
                for (final control in controls) ...[const SizedBox(width: 4), control],
              ],
            ),
          ),
          if (search != null)
            Padding(padding: EdgeInsets.fromLTRB(inset, 12, inset, 0), child: search),
          if (chips != null) Padding(padding: const EdgeInsets.only(top: 12), child: chips),
        ],
      ),
    );
  }
}

class LoadingBlock extends StatelessWidget {
  const LoadingBlock({super.key, this.message});

  final String? message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 34,
            height: 34,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
          if (message != null) ...[
            const SizedBox(height: 14),
            Text(message!, style: TextStyle(color: context.palette.muted, fontSize: 14)),
          ],
        ],
      ),
    );
  }
}

class EmptyBlock extends StatelessWidget {
  const EmptyBlock({super.key, required this.message, this.icon = Icons.inbox_outlined});

  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 42, color: context.palette.muted.withValues(alpha: 0.6)),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: context.palette.muted, fontSize: 14),
            ),
          ),
        ],
      ),
    );
  }
}

class ErrorBlock extends StatelessWidget {
  const ErrorBlock({super.key, required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.wifi_off_rounded, size: 46, color: AppColors.red),
            const SizedBox(height: 12),
            const Text(
              'Could not load content',
              style: TextStyle(color: AppColors.textPrimary, fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
              ),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 16),
              PillButton(label: 'Retry', icon: Icons.refresh, primary: true, onPressed: onRetry),
            ],
          ],
        ),
      ),
    );
  }
}

/// Read-only labelled value row (used on the account / playlist screens).
class InfoRow extends StatelessWidget {
  const InfoRow({super.key, required this.label, required this.value, this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 116,
            child: Text(label, style: TextStyle(color: context.palette.muted, fontSize: 14)),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: TextStyle(
                color: color ?? Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Ticking clock, matching the header of the original home screen.
class LiveClock extends StatefulWidget {
  const LiveClock({super.key, this.style});

  final TextStyle? style;

  @override
  State<LiveClock> createState() => _LiveClockState();
}

class _LiveClockState extends State<LiveClock> {
  late Timer _timer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Text(
      formatClock(_now),
      style: widget.style ??
          const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: 1.2,
          ),
    );
  }
}

/// Confirmation dialog helper.
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirm',
  String cancelLabel = 'Cancel',
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Text(message, style: const TextStyle(fontSize: 13, color: AppColors.textMuted)),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(cancelLabel, style: const TextStyle(color: AppColors.textMuted)),
        ),
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(true),
          style: ElevatedButton.styleFrom(backgroundColor: AppPalette.of(context).accent, elevation: 0),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Says that a refresh failed while what was saved before it stays on screen —
/// which otherwise looks exactly like a refresh that found nothing new.
void showRefreshFailed(BuildContext context) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      const SnackBar(
        content: Text('The playlist could not be refreshed. Anything saved before is still here.'),
      ),
    );
}
