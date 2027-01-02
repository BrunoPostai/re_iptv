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
import '../../widgets/category_chips.dart';
import '../../widgets/category_drawer.dart';
import '../../widgets/channel_card.dart';
import '../../widgets/common.dart';
import '../../widgets/pill_button.dart';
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
    final compact = WindowClass.of(context).isCompact;

    Widget picker(Channel channel) => _ReplayPicker(
          // Another channel starts at the top of its own day.
          key: ValueKey(channel.streamId),
          channel: channel,
          epg: _epg,
          loadingEpg: _loadingEpg,
          date: _date,
          time: _time,
          duration: _duration,
          onDate: (value) => setState(() => _date = value),
          onTime: (value) => setState(() => _time = value),
          onDuration: (value) => setState(() => _duration = value),
          onPlay: _hasArchive ? () => _play() : null,
          onPlayProgram: (program) => _play(
            start: program.start,
            duration: program.end.difference(program.start).inMinutes.clamp(1, 240),
          ),
          onClose: compact ? () => setState(() => _selected = null) : null,
        );

    return BlocBuilder<ContentBloc, ContentState>(
      builder: (context, state) {
        final bloc = context.read<ContentBloc>();
        void select(String id) => bloc.add(ContentCategorySelected(id));
        final selected = _selected;
        final list = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ScreenHeader(
              heading: ScreenHeading(title: settings.l10n.t('replay')),
              search: SearchField(
                width: compact ? null : 250,
                hint: settings.l10n.t('search_hint'),
                onChanged: (value) => bloc.add(ContentQueryChanged(value)),
              ),
              chips: CategoryChips(
                rows: state.rows,
                selectedId: state.selectedCategoryId,
                isHidden: settings.isHidden,
                onSelected: select,
                onMore: () => _scaffoldKey.currentState?.openDrawer(),
              ),
            ),
            Expanded(child: _channels(state, settings.isHidden, compact: compact)),
          ],
        );
        return PopScope(
          // A phone shows the picker as the page, so back returns to the list of
          // channels before it leaves the screen.
          canPop: !compact || selected == null,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) setState(() => _selected = null);
          },
          child: Scaffold(
            key: _scaffoldKey,
            drawer: CategoryDrawer(
              rows: state.rows,
              selectedId: state.selectedCategoryId,
              onSelected: select,
              isHidden: settings.isHidden,
            ),
            body: AppBackground(
              image: settings.theme.background,
              child: Column(
                children: [
                  AppTitleBar(
                    title: config.branding.windowTitle,
                    logo: settings.theme.logoSmallFor(config.branding),
                    onBack: () {
                      if (compact && selected != null) {
                        setState(() => _selected = null);
                        return;
                      }
                      Navigator.of(context).maybePop();
                    },
                  ),
                  Expanded(
                    child: compact
                        // Kept under the picker, so that going back finds the
                        // search and the place in the list.
                        ? IndexedStack(
                            index: selected == null ? 0 : 1,
                            sizing: StackFit.expand,
                            children: [
                              list,
                              if (selected == null)
                                const SizedBox.shrink()
                              else
                                picker(selected),
                            ],
                          )
                        : Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(child: list),
                              SizedBox(
                                width: WindowClass.of(context).isExpanded ? 380 : 320,
                                child: selected == null
                                    ? const EmptyBlock(
                                        message: 'Pick a channel to see what you can replay.',
                                        icon: Icons.history,
                                      )
                                    : picker(selected),
                              ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _channels(
    ContentState state,
    bool Function(String id) isHidden, {
    required bool compact,
  }) {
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
      return EmptyBlock(
        message: state.query.trim().isEmpty &&
                state.selectedCategoryId == ContentState.allCategoryId
            ? 'No channel in this playlist can be replayed.'
            : 'No channel here can be replayed.',
        icon: Icons.history_toggle_off,
      );
    }
    String note(Channel channel) =>
        channel.archiveDuration == 1 ? 'The last day' : 'The last ${channel.archiveDuration} days';
    if (compact) {
      return ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        itemExtent: textRoom(context, 62) + 8,
        itemCount: archived.length,
        itemBuilder: (context, index) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: ChannelCard.row(
            channel: archived[index],
            guide: null,
            note: note(archived[index]),
            locked: isHidden(archived[index].categoryId),
            onTap: () => _selectChannel(archived[index]),
          ),
        ),
      );
    }
    return GridView.builder(
      key: PageStorageKey('replay-${state.selectedCategoryId}'),
      padding: EdgeInsets.fromLTRB(pageInset(context), 18, 20, 24),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 272,
        mainAxisExtent: ChannelCard.noteHeightOf(context),
        mainAxisSpacing: 14,
        crossAxisSpacing: 14,
      ),
      itemCount: archived.length,
      itemBuilder: (context, index) => ChannelCard(
        channel: archived[index],
        guide: null,
        note: note(archived[index]),
        selected: _selected?.streamId == archived[index].streamId,
        locked: isHidden(archived[index].categoryId),
        onTap: () => _selectChannel(archived[index]),
      ),
    );
  }
}

/// One channel's last days, and what it showed on the chosen one.
class _ReplayPicker extends StatelessWidget {
  const _ReplayPicker({
    super.key,
    required this.channel,
    required this.epg,
    required this.loadingEpg,
    required this.date,
    required this.time,
    required this.duration,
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
  final ValueChanged<DateTime> onDate;
  final ValueChanged<TimeOfDay> onTime;
  final ValueChanged<int> onDuration;
  final VoidCallback? onPlay;
  final ValueChanged<EpgProgram> onPlayProgram;

  /// Back to the channels. Null beside them.
  final VoidCallback? onClose;

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final now = DateTime.now();
    final days = [
      for (var i = 0; i < channel.archiveDuration.clamp(1, 60); i++)
        DateTime(now.year, now.month, now.day - i),
    ];
    final isToday = _sameDay(date, now);
    // What has not begun cannot be replayed yet.
    final programmes = epg
        .where((program) =>
            program.start.isBefore(now) &&
            // Today takes in what ran past midnight.
            (_sameDay(program.start, date) || isToday && program.end.isAfter(days.first)))
        .toList()
      ..sort((a, b) => b.start.compareTo(a.start));
    final inset = onClose == null ? 20.0 : 16.0;

    return ListView(
      padding: const EdgeInsets.only(top: 8, bottom: 24),
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: inset),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  channel.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    height: 1.15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              if (onClose != null) PillButton(label: 'Channels', height: 40, onPressed: onClose),
            ],
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: inset),
            itemCount: days.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, index) => PillChip(
              label: switch (index) {
                0 => 'Today',
                1 => 'Yesterday',
                _ => '${_weekdays[days[index].weekday - 1]} ${days[index].day}',
              },
              selected: _sameDay(days[index], date),
              onTap: () => onDate(days[index]),
            ),
          ),
        ),
        const SizedBox(height: 18),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: inset),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isToday && loadingEpg)
                const LoadingBlock(message: 'Loading guide...')
              else if (programmes.isNotEmpty) ...[
                for (final program in programmes) _programme(palette, program),
                const SizedBox(height: 14),
                const SectionTitle('Another time'),
                const SizedBox(height: 10),
              ] else ...[
                Text(
                  isToday
                      ? 'There is no guide for today. Choose when to start.'
                      : 'The guide only covers today. Choose when to start on this day.',
                  style: TextStyle(color: palette.muted, fontSize: 14),
                ),
                const SizedBox(height: 14),
              ],
              _manual(context),
            ],
          ),
        ),
      ],
    );
  }

  Widget _programme(AppPalette palette, EpgProgram program) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        button: true,
        child: Material(
          color: palette.surface,
          borderRadius: BorderRadius.circular(10),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => onPlayProgram(program),
            hoverColor: palette.surfaceRaised,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
              child: Row(
                children: [
                  SizedBox(
                    width: 52,
                    child: Text(
                      clockOf(program.start),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          program.title.isEmpty ? 'No title' : program.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            height: 1.25,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          program.isNow
                              ? 'On now, from the start'
                              : formatMinutes(program.end.difference(program.start).inMinutes),
                          style: TextStyle(color: palette.muted, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(Icons.play_arrow_rounded, size: 24, color: palette.muted),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _manual(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PillButton(
            label: 'Start at ${clockOf(DateTime(2000, 1, 1, time.hour, time.minute))}',
            icon: Icons.schedule,
            onPressed: () async {
              final picked = await showTimePicker(context: context, initialTime: time);
              if (picked != null) onTime(picked);
            },
          ),
          const SizedBox(height: 12),
          Text(
            'Play for ${formatMinutes(duration)}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          Slider(
            value: duration.toDouble(),
            min: 15,
            max: 240,
            divisions: (240 - 15) ~/ 15,
            label: formatMinutes(duration),
            activeColor: palette.accent,
            inactiveColor: palette.surfaceRaised,
            onChanged: (value) => onDuration(value.round()),
          ),
          const SizedBox(height: 4),
          PillButton(
            label: 'Play',
            icon: Icons.play_arrow_rounded,
            primary: true,
            onPressed: onPlay,
          ),
        ],
      ),
    );
  }
}
