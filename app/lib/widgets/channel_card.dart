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
    this.note,
  }) : row = false;

  /// The same card lying down, for the list a phone shows.
  const ChannelCard.row({
    super.key,
    required this.channel,
    required this.guide,
    required this.onTap,
    this.onLongPress,
    this.selected = false,
    this.locked = false,
    this.favorite = false,
    this.onToggleFavorite,
    this.note,
  }) : row = true;

  /// What a shelf or a grid gives one: the name's band, and the words under it.
  static double heightOf(BuildContext context) => 50 + textRoom(context, 84);

  /// Without a guide there is less to say.
  static double noteHeightOf(BuildContext context) => 50 + textRoom(context, 64);

  static double rowHeightOf(BuildContext context) => textRoom(context, 78);

  final bool row;
  final Channel channel;

  /// Where what is on comes from. Null where that is beside the point.
  final GuideLoader? guide;

  /// Said instead of what is on.
  final String? note;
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
    if (!widget.locked) widget.guide?.want(widget.channel.streamId);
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
    if (!old.locked) old.guide?.release(old.channel.streamId);
    if (!widget.locked) widget.guide?.want(widget.channel.streamId);
  }

  @override
  void dispose() {
    _minute?.cancel();
    if (!widget.locked) widget.guide?.release(widget.channel.streamId);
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
            child: widget.row ? _lying(palette, channel) : _standing(palette, channel),
          ),
        ),
      ),
    );
  }

  Widget _standing(AppPalette palette, Channel channel) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(channel),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 9, 14, 12),
              child: _said(palette, channel),
            ),
          ),
        ],
      );

  Widget _lying(AppPalette palette, Channel channel) => Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: 68,
            color: ChannelCard.colorOf(channel),
            alignment: Alignment.center,
            child: channel.icon.isEmpty
                ? Text(
                    channel.name.trim().isEmpty
                        ? '?'
                        : channel.name.trim().characters.first.toUpperCase(),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.w900,
                    ),
                  )
                : SizedBox(
                    width: 48,
                    height: 48,
                    child: SmartImage(
                      path: channel.icon,
                      fit: BoxFit.contain,
                      fallbackText: channel.name,
                      borderRadius: 6,
                    ),
                  ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 9, 6, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    channel.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Expanded(child: _said(palette, channel)),
                ],
              ),
            ),
          ),
          if (widget.locked)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Icon(Icons.lock_outline, size: 18, color: palette.muted),
            ),
          if (widget.onToggleFavorite != null) _heart(off: palette.muted),
        ],
      );

  /// What the card says under the channel's name.
  Widget _said(AppPalette palette, Channel channel) {
    if (widget.locked) return _status(palette, 'Locked', 'Opens with your PIN', null);
    final guide = widget.guide;
    if (widget.note case final note?) return _status(palette, note, '', null);
    if (guide == null) return const SizedBox.shrink();
    return ValueListenableBuilder(
      valueListenable: guide.guide(channel.streamId),
      builder: (_, programs, __) => _onAir(palette, programs),
    );
  }

  Widget _heart({required Color off}) => IconButton(
        tooltip: widget.favorite ? 'Remove from favourites' : 'Add to favourites',
        onPressed: widget.onToggleFavorite,
        icon: Icon(
          widget.favorite ? Icons.favorite : Icons.favorite_border,
          size: 18,
          color: widget.favorite ? Colors.white : off,
        ),
      );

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
          if (heart) _heart(off: Colors.white),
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
    if (widget.row) {
      // The name has its own line above, so these two share one.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: progress == null ? palette.muted : Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (progress != null) ...[
                const SizedBox(width: 8),
                Text(detail, style: TextStyle(color: palette.muted, fontSize: 13)),
              ],
            ],
          ),
          const Spacer(),
          if (progress != null) ProgressLine(value: progress),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700),
        ),
        if (detail.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            detail,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: palette.muted, fontSize: 13, fontWeight: FontWeight.w500),
          ),
        ],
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
