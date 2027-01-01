import 'dart:async';

import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/formatters.dart';
import '../data/models/models.dart';
import '../features/live/guide_loader.dart';
import 'common.dart';
import 'smart_image.dart';

/// A channel as a card: its name on a colour of its own, and what it is showing.
class ChannelCard extends StatefulWidget {
  const ChannelCard({
    super.key,
    required this.channel,
    required this.guide,
    required this.onTap,
    this.onLongPress,
    this.selected = false,
    this.locked = false,
    this.favorite = false,
    this.onToggleFavorite,
  });

  /// What a shelf or a grid gives one: the name's band, and the words under it.
  static double heightOf(BuildContext context) => 50 + textRoom(context, 84);

  final Channel channel;
  final GuideLoader guide;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool selected;

  /// Behind parental control: what it is showing is not said, nor asked for.
  final bool locked;
  final bool favorite;
  final VoidCallback? onToggleFavorite;

  /// Dark enough for white lettering, and told apart by more than their hue.
  static const colors = [
    Color(0xFFC8372D),
    Color(0xFF8E2A63),
    Color(0xFF2C6FBB),
    Color(0xFF3B4A5E),
    Color(0xFF916615),
    Color(0xFF2F7A4B),
    Color(0xFFB85414),
    Color(0xFF5B4AA0),
    Color(0xFF0E757C),
  ];

  /// By the channel's place in the list, which keeps neighbours apart and gives
  /// a channel the same colour wherever it is shown.
  static Color colorOf(Channel channel) =>
      colors[(channel.num > 0 ? channel.num : channel.streamId).abs() % colors.length];

  @override
  State<ChannelCard> createState() => _ChannelCardState();
}

class _ChannelCardState extends State<ChannelCard> {
  bool _hovered = false;
  Timer? _minute;

  @override
  void initState() {
    super.initState();
    if (!widget.locked) widget.guide.want(widget.channel.streamId);
    // What is on air, and how far through it is, moves on by itself.
    _minute = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(ChannelCard old) {
    super.didUpdateWidget(old);
    final same = old.channel.streamId == widget.channel.streamId &&
        old.locked == widget.locked &&
        identical(old.guide, widget.guide);
    if (same) return;
    if (!old.locked) old.guide.release(old.channel.streamId);
    if (!widget.locked) widget.guide.want(widget.channel.streamId);
  }

  @override
  void dispose() {
    _minute?.cancel();
    if (!widget.locked) widget.guide.release(widget.channel.streamId);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final channel = widget.channel;
    return Semantics(
      button: true,
      selected: widget.selected,
      child: Material(
        color: _hovered ? palette.surfaceRaised : palette.surface,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          onHover: (value) => setState(() => _hovered = value),
          child: Container(
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: widget.selected ? Border.all(color: Colors.white, width: 3) : null,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(channel),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 9, 14, 12),
                    child: widget.locked
                        ? _status(palette, 'Locked', 'Opens with your PIN', null)
                        : ValueListenableBuilder(
                            valueListenable: widget.guide.guide(channel.streamId),
                            builder: (_, programs, __) => _onAir(palette, programs),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(Channel channel) {
    final heart = widget.onToggleFavorite != null && (widget.favorite || _hovered);
    return Container(
      height: 50,
      color: ChannelCard.colorOf(channel),
      padding: EdgeInsets.only(left: 10, right: heart ? 2 : 12),
      child: Row(
        children: [
          if (channel.icon.isNotEmpty) ...[
            SizedBox(
              width: 32,
              height: 32,
              child: SmartImage(
                path: channel.icon,
                fit: BoxFit.contain,
                fallbackText: channel.name,
                borderRadius: 5,
              ),
            ),
            const SizedBox(width: 10),
          ] else
            const SizedBox(width: 4),
          Expanded(
            child: Text(
              channel.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          if (widget.locked) const Icon(Icons.lock_outline, size: 17, color: Colors.white),
          if (heart)
            IconButton(
              tooltip: widget.favorite ? 'Remove from favourites' : 'Add to favourites',
              onPressed: widget.onToggleFavorite,
              icon: Icon(
                widget.favorite ? Icons.favorite : Icons.favorite_border,
                size: 18,
                color: Colors.white,
              ),
            ),
        ],
      ),
    );
  }

  Widget _onAir(AppPalette palette, List<EpgProgram>? programs) {
    // Until the guide answers there is nothing to say about it.
    if (programs == null) return _status(palette, 'Live now', '', null);
    final at = programs.indexWhere((program) => program.isNow);
    if (at < 0) {
      return _status(palette, 'Live now', 'No guide from this provider', null);
    }
    final program = programs[at];
    return _status(
      palette,
      program.title.isEmpty ? 'No title' : program.title,
      'Until ${clockOf(program.end)}',
      progressOf(program),
    );
  }

  Widget _status(AppPalette palette, String title, String detail, double? progress) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 2),
        Text(
          detail,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: palette.muted, fontSize: 13, fontWeight: FontWeight.w500),
        ),
        const Spacer(),
        if (progress != null) ProgressLine(value: progress),
      ],
    );
  }
}

/// `21:05`, as the guide writes it.
String clockOf(DateTime date) => '${twoDigits(date.hour)}:${twoDigits(date.minute)}';

/// How much of a programme has gone by, from 0 to 1.
double progressOf(EpgProgram program) {
  final length = program.end.difference(program.start).inSeconds;
  if (length <= 0) return 0;
  return (DateTime.now().difference(program.start).inSeconds / length).clamp(0.0, 1.0);
}

/// How far through something is, in the theme's accent.
class ProgressLine extends StatelessWidget {
  const ProgressLine({super.key, required this.value, this.height = 4});

  final double value;
  final double height;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: LinearProgressIndicator(
        value: value,
        minHeight: height,
        backgroundColor: Color.lerp(palette.surfaceRaised, Colors.white, 0.12),
        valueColor: AlwaysStoppedAnimation(palette.accent),
      ),
    );
  }
}
