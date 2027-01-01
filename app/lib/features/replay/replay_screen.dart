import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../blocs/content_bloc.dart';
import '../../blocs/settings_bloc.dart';
import '../../core/config/app_config.dart';
import '../../core/di/injector.dart';
import '../../core/platform/window_class.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/models.dart';
import '../../data/repositories/content_repository.dart';
import '../../data/repositories/playlist_repository.dart';
import '../../data/sources/playlist_source.dart';
import '../../widgets/category_sidebar.dart';
import '../../widgets/common.dart';
import '../../widgets/media_grid.dart';
import '../../widgets/pin_dialog.dart';
import '../../widgets/search_field.dart';
import '../../widgets/title_bar.dart';
import '../player/player_screen.dart';

/// Catch-up / replay: pick an archive channel, a date and a start time.
class ReplayScreen extends StatelessWidget {
  const ReplayScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.read<SettingsBloc>().state;
    return BlocProvider<ContentBloc>(
      create: (_) => ContentBloc(
        getIt<ContentRepository>(),
        getIt<PlaylistRepository>(),
      )..add(ContentStarted(ContentKind.live, sortType: settings.sortType)),
      child: const _ReplayBody(),
    );
  }
}

class _ReplayBody extends StatefulWidget {
  const _ReplayBody();

  @override
  State<_ReplayBody> createState() => _ReplayBodyState();
}

class _ReplayBodyState extends State<_ReplayBody> {
  Channel? _selected;
  DateTime _date = DateTime.now();
  TimeOfDay _time = TimeOfDay(hour: 12, minute: 0);
  int _duration = 60;
  List<EpgProgram> _epg = const [];
  bool _loadingEpg = false;

  /// Opens the category drawer, which only exists when there is no room for a
  /// sidebar beside the list.
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  bool get _hasArchive => _selected?.hasArchive ?? false;

  Future<void> _play({DateTime? start, int? duration}) async {
    final channel = _selected;
    if (channel == null) return;
    final playlist = getIt<PlaylistRepository>().active;
    if (playlist == null) return;
    final when = start ??
        DateTime(_date.year, _date.month, _date.day, _time.hour, _time.minute);
    final minutes = duration ?? _duration;
    final url = getIt<PlaylistRepository>().sourceFor(playlist).timeshiftUrl(channel, when, minutes);
    if (url == null || url.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Catch-up is not available for this playlist type.')),
      );
      return;
    }
    if (!await unlockCategory(context, channel.categoryId) || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          item: MediaItem(
            title: channel.name,
            subtitle:
                'Catch up · ${formatDate(when)} ${TimeOfDay.fromDateTime(when).format(context)}',
            image: channel.icon,
            url: url,
            streamId: channel.streamId,
            kind: 'live',
            parentId: channel.streamId,
          ),
        ),
      ),
    );
  }

  /// Selects a catch-up channel and loads today's guide for the timeline.
  Future<void> _selectChannel(Channel channel) async {
    setState(() {
      _selected = channel;
      _date = DateTime.now();
      _duration = (channel.archiveDuration * 60).clamp(15, 240);
      _epg = const [];
      _loadingEpg = true;
    });
    final playlist = getIt<PlaylistRepository>().active;
    if (playlist == null) {
      if (mounted) setState(() => _loadingEpg = false);
      return;
    }
    final epg = await getIt<ContentRepository>().shortEpg(playlist, channel.streamId);
    if (!mounted || _selected?.streamId != channel.streamId) return;
    setState(() {
      _epg = epg;
      _loadingEpg = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final config = getIt<AppConfig>();
    final settings = context.watch<SettingsBloc>().state;
    final window = _selected?.archiveDuration ?? 7;
    final compact = WindowClass.of(context).isCompact;

    final panel = _ReplayPanel(
      width: compact ? null : 320,
      channel: _selected,
      date: _date,
      time: _time,
      duration: _duration,
      maxDays: window,
      onDate: (value) => setState(() => _date = value),
      onTime: (value) => setState(() => _time = value),
      onDuration: (value) => setState(() => _duration = value),
      onPlay: _hasArchive ? () => _play() : null,
    );

    final timeline = _selected == null
        ? null
        : _ReplayTimeline(
            channel: _selected!,
            epg: _epg,
            loadingEpg: _loadingEpg,
            date: _date,
            time: _time,
            duration: _duration,
            maxDays: window,
            onDate: (value) => setState(() => _date = value),
            onTime: (value) => setState(() => _time = value),
            onDuration: (value) => setState(() => _duration = value),
            onPlay: _hasArchive ? () => _play() : null,
            onPlayProgram: (program) => _play(
              start: program.start,
              duration: program.end.difference(program.start).inMinutes.clamp(1, 240),
            ),
            onClose: () => setState(() => _selected = null),
          );

    return BlocBuilder<ContentBloc, ContentState>(
      builder: (context, state) => PopScope(
        // A phone shows the picker as the page, so back returns to the list of
        // catch-up channels before it leaves the screen.
        canPop: !compact || _selected == null,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) setState(() => _selected = null);
        },
        child: Scaffold(
          key: _scaffoldKey,
          drawer: compact
              ? Drawer(
                  // The sidebar's own colour is 80% opaque, which reads as glass
                  // beside a list and as the list behind it showing through a
                  // drawer; the drawer gets a solid floor to sit on.
                  backgroundColor: const Color(0xFF04080F),
                  child: SafeArea(
                    child: Builder(
                      builder: (drawerContext) => CategorySidebar(
                        width: double.infinity,
                        rows: state.rows,
                        selectedId: state.selectedCategoryId,
                        onSelected: (id) {
                          Navigator.pop(drawerContext);
                          context.read<ContentBloc>().add(ContentCategorySelected(id));
                        },
                        isHidden: settings.isHidden,
                      ),
                    ),
                  ),
                )
              : null,
          body: AppBackground(
            image: settings.theme.background,
            child: Column(
              children: [
                AppTitleBar(
                  title: config.branding.windowTitle,
                  logo: settings.theme.logoSmallFor(config.branding),
                  onBack: () {
                    if (compact && _selected != null) {
                      setState(() => _selected = null);
                      return;
                    }
                    Navigator.of(context).maybePop();
                  },
                  actions: [
                    if (compact)
                      IconButton(
                        tooltip: 'Categories',
                        onPressed: () => _scaffoldKey.currentState?.openDrawer(),
                        icon: const Icon(
                          Icons.format_list_bulleted,
                          color: AppColors.textMuted,
                          size: 18,
                        ),
                      ),
                  ],
                ),
                ScreenHeader(
                  heading: const ScreenHeading(title: 'Catch Up'),
                  search: SearchField(
                    width: compact ? null : 250,
                    hint: settings.l10n.t('search_hint'),
                    onChanged: (value) =>
                        context.read<ContentBloc>().add(ContentQueryChanged(value)),
                  ),
                ),
                Expanded(
                  child: compact
                      ? (_selected == null ? _buildChannelList(state) : timeline!)
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            CategorySidebar(
                              rows: state.rows,
                              selectedId: state.selectedCategoryId,
                              onSelected: (id) => context
                                  .read<ContentBloc>()
                                  .add(ContentCategorySelected(id)),
                              isHidden: settings.isHidden,
                            ),
                            Expanded(child: _buildChannelList(state)),
                            panel,
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildChannelList(ContentState state) {
    if (state.loading && state.rows.isEmpty) {
      return const LoadingBlock(message: 'Loading channels...');
    }
    if (state.error != null && state.rows.isEmpty) {
      return ErrorBlock(
        message: state.error!,
        onRetry: () => context.read<ContentBloc>().add(const ContentRefreshed()),
      );
    }
    final archived = state.channels.where((c) => c.hasArchive).toList();
    if (archived.isEmpty) {
      return const EmptyBlock(
        message: 'No catch-up channels for this playlist.',
        icon: Icons.history_toggle_off,
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: archived.length,
      itemBuilder: (context, index) {
        final channel = archived[index];
        return ChannelRow(
          name: channel.name,
          image: channel.icon,
          number: channel.num == 0 ? index + 1 : channel.num,
          onTap: () => _selectChannel(channel),
          trailing: Text(
            '${channel.archiveDuration}d',
            style: TextStyle(color: AppPalette.of(context).accent, fontSize: 11),
          ),
        );
      },
    );
  }
}

/// The phone catch-up page: one channel, its last days as chips, and the
/// programme timeline for today.
class _ReplayTimeline extends StatelessWidget {
  const _ReplayTimeline({
    required this.channel,
    required this.epg,
    required this.loadingEpg,
    required this.date,
    required this.time,
    required this.duration,
    required this.maxDays,
    required this.onDate,
    required this.onTime,
    required this.onDuration,
    required this.onPlay,
    required this.onPlayProgram,
    required this.onClose,
  });

  final Channel channel;
  final List<EpgProgram> epg;
  final bool loadingEpg;
  final DateTime date;
  final TimeOfDay time;
  final int duration;
  final int maxDays;
  final ValueChanged<DateTime> onDate;
  final ValueChanged<TimeOfDay> onTime;
  final ValueChanged<int> onDuration;
  final VoidCallback? onPlay;
  final ValueChanged<EpgProgram> onPlayProgram;
  final VoidCallback onClose;

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static String _weekday(int weekday) =>
      const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][weekday - 1];

  static String _hhmm(DateTime value) =>
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final days = [
      for (var i = 0; i < maxDays.clamp(1, 7); i++)
        DateTime(now.year, now.month, now.day).subtract(Duration(days: i)),
    ];
    final isToday = _sameDay(date, today);
    final programmes = epg.where((program) => _sameDay(program.start, date)).toList()
      ..sort((a, b) => a.start.compareTo(b.start));

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    channel.name,
                    style: TextStyle(
                      color: palette.accent,
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Last ${maxDays.clamp(1, 7)} days · catch-up available for ${channel.archiveDuration} days',
                    style: const TextStyle(color: AppColors.textMuted, fontSize: 11),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: onClose,
              style: TextButton.styleFrom(foregroundColor: palette.accent),
              child: const Text('Channels', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 56,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: days.length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (_, index) {
              final day = days[index];
              final selected = _sameDay(day, date);
              final label = index == 0
                  ? 'Today'
                  : index == 1
                      ? 'Yesterday'
                      : _weekday(day.weekday);
              return GestureDetector(
                onTap: () => onDate(day),
                child: Container(
                  width: 64,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  decoration: BoxDecoration(
                    color: selected
                        ? palette.accent.withValues(alpha: 0.16)
                        : Colors.black.withValues(alpha: 0.22),
                    border: Border.all(
                      color: selected ? palette.accent : AppColors.divider,
                    ),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          color: selected ? palette.accent : AppColors.textMuted,
                          fontSize: 9.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${day.day}',
                        style: TextStyle(
                          color: selected ? palette.accent : AppColors.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 16),
        if (isToday && loadingEpg)
          const LoadingBlock(message: 'Loading guide...')
        else if (programmes.isNotEmpty) ...[
          Text(
            'PROGRAMMES',
            style: TextStyle(
              color: palette.accent,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 6),
          for (final program in programmes) _programme(context, program),
          const Divider(height: 28, color: AppColors.divider),
          Row(
            children: [
              const Text('Different start time', style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: () => _pickTime(context),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  side: const BorderSide(color: AppColors.divider),
                  minimumSize: const Size(0, 32),
                ),
                child: Text(time.format(context), style: const TextStyle(fontSize: 11.5)),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: onPlay,
                icon: const Icon(Icons.play_arrow, size: 17),
                label: const Text('Play', style: TextStyle(fontSize: 12)),
                style: TextButton.styleFrom(foregroundColor: palette.accent),
              ),
            ],
          ),
        ] else
          _manual(context, isToday: isToday),
      ],
    );
  }

  Widget _programme(BuildContext context, EpgProgram program) {
    final palette = context.palette;
    final minutes = program.end.difference(program.start).inMinutes;
    return GestureDetector(
      onTap: () => onPlayProgram(program),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: program.isNow
              ? palette.accent.withValues(alpha: 0.12)
              : Colors.black.withValues(alpha: 0.2),
          border: Border.all(
            color: program.isNow ? palette.accent : AppColors.divider,
          ),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 48,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _hhmm(program.start),
                    style: TextStyle(
                      color: palette.accent,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    _hhmm(program.end),
                    style: const TextStyle(color: AppColors.textMuted, fontSize: 10),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    program.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (program.description.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        program.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppColors.textMuted, fontSize: 10.5),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              formatMinutes(minutes),
              style: const TextStyle(color: AppColors.textMuted, fontSize: 10.5),
            ),
            const SizedBox(width: 6),
            Icon(Icons.play_circle_outline, size: 20, color: palette.accent),
          ],
        ),
      ),
    );
  }

  Widget _manual(BuildContext context, {required bool isToday}) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.2),
            border: Border.all(color: AppColors.divider),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isToday
                    ? 'No programme guide for this channel. Choose a start time.'
                    : 'The guide is only available for today. Choose a start time for this day.',
                style: const TextStyle(color: AppColors.textMuted, fontSize: 11.5),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => _pickTime(context),
                icon: const Icon(Icons.schedule, size: 15),
                label: Text('Start at ${time.format(context)}', style: const TextStyle(fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  side: const BorderSide(color: AppColors.divider),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Duration ${formatMinutes(duration)}',
                style: const TextStyle(color: AppColors.textMuted, fontSize: 11),
              ),
              Slider(
                value: duration.toDouble(),
                min: 15,
                max: 240,
                divisions: (240 - 15) ~/ 15,
                label: formatMinutes(duration),
                activeColor: palette.accent,
                inactiveColor: Colors.white24,
                onChanged: (value) => onDuration(value.round()),
              ),
              const SizedBox(height: 4),
              AccentButton(
                label: 'Play catch-up',
                icon: Icons.play_arrow,
                onPressed: onPlay,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _pickTime(BuildContext context) async {
    final picked = await showTimePicker(context: context, initialTime: time);
    if (picked != null) onTime(picked);
  }
}

class _ReplayPanel extends StatelessWidget {
  const _ReplayPanel({
    required this.channel,
    required this.date,
    required this.time,
    required this.duration,
    required this.maxDays,
    required this.onDate,
    required this.onTime,
    required this.onDuration,
    required this.onPlay,
    this.width = 320,
  });

  /// A fixed column beside the channel list, or null to fill the page.
  final double? width;
  final Channel? channel;
  final DateTime date;
  final TimeOfDay time;
  final int duration;
  final int maxDays;
  final ValueChanged<DateTime> onDate;
  final ValueChanged<TimeOfDay> onTime;
  final ValueChanged<int> onDuration;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      width: width,
      decoration: BoxDecoration(
        color: palette.sidebar,
        border: width == null
            ? null
            : const Border(left: BorderSide(color: AppColors.divider)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'CATCH UP',
              style: TextStyle(
                color: palette.accent,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1,
              ),
            ),
            const SizedBox(height: 12),
            if (channel == null)
              const Text(
                'Select a channel with a catch-up icon to replay a past programme.',
                style: TextStyle(color: AppColors.textMuted, fontSize: 11.5),
              )
            else ...[
              Text(
                channel!.name,
                style: const TextStyle(color: AppColors.textPrimary, fontSize: 13, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Text(
                'Available for ${channel!.archiveDuration} days',
                style: const TextStyle(color: AppColors.textMuted, fontSize: 11.5),
              ),
              const Divider(height: 26, color: AppColors.divider),
              const Text('Start', style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.calendar_today, size: 14),
                      label: Text(formatDate(date), style: const TextStyle(fontSize: 12)),
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: date,
                          firstDate: DateTime.now().subtract(Duration(days: maxDays.clamp(1, 60))),
                          lastDate: DateTime.now(),
                        );
                        if (picked != null) onDate(picked);
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.textPrimary,
                        side: const BorderSide(color: AppColors.divider),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.schedule, size: 14),
                      label: Text(
                        '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
                        style: const TextStyle(fontSize: 12),
                      ),
                      onPressed: () async {
                        final picked = await showTimePicker(context: context, initialTime: time);
                        if (picked != null) onTime(picked);
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.textPrimary,
                        side: const BorderSide(color: AppColors.divider),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              const Text('Duration', style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
              Slider(
                value: duration.toDouble(),
                min: 15,
                max: 240,
                divisions: (240 - 15) ~/ 15,
                label: formatMinutes(duration),
                activeColor: palette.accent,
                inactiveColor: Colors.white24,
                onChanged: (value) => onDuration(value.round()),
              ),
              Text(
                formatMinutes(duration),
                style: const TextStyle(color: AppColors.textPrimary, fontSize: 12),
              ),
              const SizedBox(height: 18),
              AccentButton(label: 'Play catch up', icon: Icons.play_arrow, onPressed: onPlay),
            ],
          ],
        ),
      ),
    );
  }
}
