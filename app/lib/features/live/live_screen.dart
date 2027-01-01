import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../blocs/content_bloc.dart';
import '../../blocs/player_bloc.dart';
import '../../blocs/playlist_bloc.dart';
import '../../blocs/settings_bloc.dart';
import '../../core/config/app_config.dart';
import '../../core/constants.dart';
import '../../core/di/injector.dart';
import '../../core/platform/window_class.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/models.dart';
import '../../data/repositories/content_repository.dart';
import '../../data/repositories/playlist_repository.dart';
import '../../data/sources/playlist_source.dart';
import '../../widgets/category_chips.dart';
import '../../widgets/category_sidebar.dart';
import '../../widgets/channel_card.dart';
import '../../widgets/common.dart';
import '../../widgets/media_grid.dart';
import '../../widgets/pill_button.dart';
import '../../widgets/pin_dialog.dart';
import '../../widgets/search_field.dart';
import '../../widgets/smart_image.dart';
import '../../widgets/title_bar.dart';
import '../player/player_screen.dart';
import 'guide_loader.dart';

/// Live TV. A window shows a wall of channel cards beside the chosen channel; a
/// phone shows a list under a strip with its preview.
class LiveScreen extends StatelessWidget {
  const LiveScreen({super.key, this.onMenu});

  /// Opens the shell's More menu. Null when this screen is pushed on its own.
  final VoidCallback? onMenu;

  @override
  Widget build(BuildContext context) {
    final settings = context.read<SettingsBloc>().state;
    // The phone keeps this screen alive while the playlist is changed elsewhere, and
    // everything on it, down to the search typed, belongs to the playlist it was
    // opened for. A new key starts it again for the new one.
    final playlistId = context.select((PlaylistBloc bloc) => bloc.state.active?.id);
    return BlocProvider<ContentBloc>(
      key: ValueKey(playlistId),
      create: (_) => ContentBloc(
        getIt<ContentRepository>(),
        getIt<PlaylistRepository>(),
      )..add(ContentStarted(ContentKind.live, sortType: settings.sortType)),
      child: _LiveBody(onMenu: onMenu),
    );
  }
}

class _LiveBody extends StatefulWidget {
  const _LiveBody({this.onMenu});

  final VoidCallback? onMenu;

  @override
  State<_LiveBody> createState() => _LiveBodyState();
}

class _LiveBodyState extends State<_LiveBody> {
  Channel? _selected;
  List<EpgProgram> _epg = const [];
  bool _loadingEpg = false;

  /// Opens the category drawer, which only exists when there is no room for a
  /// sidebar beside the list.
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  /// Inline preview of the selected channel.
  ///
  /// Owned here rather than by the details panel so it can be torn down when
  /// playback is handed to the full player — otherwise the preview would keep
  /// playing audio underneath it. One player is reused for the lifetime of the
  /// screen: opening a stream on it replaces whatever it was playing, so
  /// browsing the list does not spawn a libmpv instance per channel.
  PlayerBloc? _preview;

  /// Bumped whenever the preview is (re)started, so the box drops a stale
  /// "off air" verdict even when the same channel is opened twice.
  int _previewSequence = 0;

  /// Opening a stream costs a player plus a network connection, so the preview
  /// and the guide request wait for the selection to settle — running down the
  /// list must not open every channel it passes over.
  static const _selectDelay = Duration(milliseconds: 350);
  Timer? _selectDebounce;

  /// Identifies the most recent selection; work that finishes after a newer one
  /// has started is discarded.
  int _selection = 0;

  /// What the channel cards say is on. Made for the playlist this screen was
  /// opened for; a change of playlist makes a new screen.
  late final GuideLoader _guide = GuideLoader((streamId) async {
    final playlist = getIt<PlaylistRepository>().active;
    if (playlist == null) return const [];
    return getIt<ContentRepository>().shortEpg(playlist, streamId);
  });

  /// Identifies the guide prefetch run for the current selection, so that a new
  /// selection stops the previous one walking the list.
  int _prefetch = 0;

  @override
  void dispose() {
    _selectDebounce?.cancel();
    _prefetch++;
    _guide.dispose();
    _stopPreview();
    super.dispose();
  }

  /// Starts a muted preview of [channel], replacing any previous one.
  void _startPreview(Channel channel) {
    final playlist = getIt<PlaylistRepository>().active;
    final url = playlist == null
        ? ''
        : getIt<PlaylistRepository>().sourceFor(playlist).liveUrl(channel);
    if (url.isEmpty) {
      // Nothing to open — drop the preview rather than leave the previous
      // channel playing under the new channel's name.
      _stopPreview();
      return;
    }
    final settings = context.read<SettingsBloc>().state;
    final config = getIt<AppConfig>();
    final bloc = _preview ??= PlayerBloc(
      settings.subtitleSize,
      volume: 0,
      title: config.branding.windowTitle,
      hardwareDecoding: config.player.hardwareDecoding,
      liveTuning: config.player.liveTuning,
    );
    _previewSequence++;
    bloc.add(PlayerOpened(MediaItem(
      title: channel.name,
      url: url,
      isLive: true,
      streamId: channel.streamId,
      kind: 'live',
      parentId: channel.streamId,
    )));
  }

  void _stopPreview() {
    final bloc = _preview;
    _preview = null;
    bloc?.close();
  }

  void _select(Channel channel) {
    // Do not preview a channel the user has hidden behind parental control —
    // that would show content the PIN is meant to guard.
    final settings = context.read<SettingsBloc>().state;
    final locked = settings.isHidden(channel.categoryId);
    final token = ++_selection;
    _selectDebounce?.cancel();
    if (locked) _stopPreview();
    setState(() {
      _selected = channel;
      _epg = const [];
      _loadingEpg = !locked;
    });
    if (locked) return;
    _selectDebounce = Timer(_selectDelay, () {
      if (!mounted || token != _selection) return;
      setState(() => _startPreview(channel));
      _loadEpg(channel, token);
      _prefetchEpg(channel);
    });
  }

  /// Fetches the guide for the channels just below [channel] in the visible list,
  /// one request at a time.
  ///
  /// The guide is the slowest part of picking a channel and the next row down is
  /// the likeliest pick, so those are fetched while the viewer looks at this one.
  /// Requests go out [epgPrefetchGap] apart and stop as soon as the selection
  /// moves; a channel already fetched is answered from the repository's cache, so
  /// settling on a channel leaves the few below it ready instead of costing a
  /// request per row.
  Future<void> _prefetchEpg(Channel channel) async {
    final playlist = getIt<PlaylistRepository>().active;
    if (playlist == null) return;
    final channels = context.read<ContentBloc>().state.channels;
    final at = channels.indexWhere((c) => c.streamId == channel.streamId);
    if (at < 0) return;
    final token = ++_prefetch;
    final content = getIt<ContentRepository>();
    for (final next in channels.skip(at + 1).take(epgPrefetchAhead)) {
      await Future<void>.delayed(epgPrefetchGap);
      if (!mounted || token != _prefetch) return;
      await content.shortEpg(playlist, next.streamId);
    }
  }

  Future<void> _loadEpg(Channel channel, int token) async {
    final playlist = getIt<PlaylistRepository>().active;
    if (playlist == null) {
      if (mounted && token == _selection) setState(() => _loadingEpg = false);
      return;
    }
    final programs = await getIt<ContentRepository>().shortEpg(playlist, channel.streamId);
    if (!mounted || token != _selection) return;
    setState(() {
      _epg = programs;
      _loadingEpg = false;
    });
  }

  Future<void> _play(Channel channel) async {
    if (!await unlockCategory(context, channel.categoryId) || !mounted) return;
    // A deliberate play: abandon whatever is still pending for the previously
    // selected channel.
    _selectDebounce?.cancel();
    _selection++;
    final playlist = getIt<PlaylistRepository>().active;
    if (playlist == null) return;
    final source = getIt<PlaylistRepository>().sourceFor(playlist);
    final url = source.liveUrl(channel);
    if (url.isEmpty) return;

    // Hand the stream over to the full player: stop the preview first so the
    // two do not play at once, then bring it back when the player is closed.
    _stopPreview();
    setState(() {});

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          item: MediaItem(
            title: channel.name,
            subtitle: playlist.name,
            image: channel.icon,
            url: url,
            isLive: true,
            streamId: channel.streamId,
            kind: 'live',
            parentId: channel.streamId,
          ),
        ),
      ),
    );
    if (!mounted) return;
    await getIt<ContentRepository>().markWatched(playlist, ContentKind.live, channel.streamId);
    if (!mounted) return;
    // Watching only changes watch state; reloading the whole catalogue here
    // re-read and re-decoded every channel and froze the list on large
    // playlists.
    context.read<ContentBloc>().add(const ContentWatchStateReloaded());
    setState(() => _startPreview(channel));
  }

  /// Where the programme on [channel] now can be watched from its beginning, or
  /// null when the channel keeps no archive or its guide does not say.
  String? _startOverUrl(Channel channel) {
    final playlist = getIt<PlaylistRepository>().active;
    if (playlist == null || !channel.hasArchive) return null;
    for (final program in _epg) {
      if (!program.isNow || !program.hasUsableTime) continue;
      final minutes = program.end.difference(program.start).inMinutes.clamp(1, 240);
      return getIt<PlaylistRepository>()
          .sourceFor(playlist)
          .timeshiftUrl(channel, program.start, minutes);
    }
    return null;
  }

  Future<void> _startOver(Channel channel, String url) async {
    if (!await unlockCategory(context, channel.categoryId) || !mounted) return;
    _selectDebounce?.cancel();
    _selection++;
    _stopPreview();
    setState(() {});
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          item: MediaItem(
            title: channel.name,
            subtitle: 'From the start',
            image: channel.icon,
            url: url,
            streamId: channel.streamId,
            kind: 'live',
            parentId: channel.streamId,
          ),
        ),
      ),
    );
    if (mounted) setState(() => _startPreview(channel));
  }

  @override
  Widget build(BuildContext context) {
    final config = getIt<AppConfig>();
    final settings = context.watch<SettingsBloc>().state;
    final compact = WindowClass.of(context).isCompact;

    // A phone gets one pane at a time, with the categories in a drawer. A window
    // has the cards and the chosen channel side by side; the drawer is there for
    // the categories its row of chips has no room for.
    final heading = BlocBuilder<PlaylistBloc, PlaylistState>(
      builder: (context, playlistState) => ScreenHeading(
        title: 'Live Channels',
        subtitle: playlistState.active?.name,
      ),
    );
    final search = SearchField(
      width: compact ? null : 250,
      hint: settings.l10n.t('search_hint'),
      onChanged: (value) => context.read<ContentBloc>().add(ContentQueryChanged(value)),
    );
    final sort = BlocBuilder<ContentBloc, ContentState>(
      builder: (context, state) => SortDropdown(
        value: state.sortType,
        onChanged: (value) {
          context.read<ContentBloc>().add(ContentSortChanged(value));
          context.read<SettingsBloc>().add(SortTypeChanged(value));
        },
      ),
    );
    final reload = IconButton(
      tooltip: 'Reload from server',
      onPressed: () => context.read<ContentBloc>().add(const ContentRefreshed()),
      icon: const Icon(Icons.refresh, color: AppColors.textMuted, size: 20),
    );

    return BlocConsumer<ContentBloc, ContentState>(
      // With nothing saved the screen itself shows the error instead.
      listenWhen: (previous, current) =>
          previous.error != current.error && current.error != null && current.rows.isNotEmpty,
      listener: (context, _) => showRefreshFailed(context),
      builder: (context, state) => PopScope(
        // Back leaves the details page before it leaves the screen; the list is
        // the default thing to return to.
        canPop: !compact || _selected == null,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _clearSelection();
        },
        child: Scaffold(
          key: _scaffoldKey,
          drawer: _categoryDrawer(state, settings.isHidden),
          body: AppBackground(
            image: settings.theme.background,
            child: Column(
              children: [
                AppTitleBar(
                  title: config.branding.windowTitle,
                  logo: settings.theme.logoSmallFor(config.branding),
                  onMenu: widget.onMenu,
                  onBack: widget.onMenu == null
                      ? () => Navigator.of(context).maybePop()
                      : null,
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
                if (compact) ...[
                  // The heading keeps the sort order and reload button beside it
                  // and the search box takes the line below.
                  ScreenHeader(heading: heading, search: search, controls: [sort, reload]),
                  if (_selected != null) _compactPreview(settings.isHidden),
                  Expanded(child: _buildList(state)),
                ] else
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: _wall(
                            state,
                            settings.isHidden,
                            title: settings.l10n.t('live_tv'),
                            controls: [
                              Flexible(child: search),
                              const SizedBox(width: 10),
                              sort,
                              reload,
                            ],
                          ),
                        ),
                        _detailsPanel(hidden: settings.isHidden),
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

  /// The window's left side: heading, categories and the channel cards.
  Widget _wall(
    ContentState state,
    bool Function(String id) hidden, {
    required String title,
    required List<Widget> controls,
  }) {
    final narrow = !WindowClass.of(context).isExpanded;
    final inset = narrow ? 16.0 : 36.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(inset, 0, 20, 0),
          child: Row(
            children: [
              ScreenHeading(title: title),
              const SizedBox(width: 24),
              Expanded(
                child: Row(mainAxisAlignment: MainAxisAlignment.end, children: controls),
              ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(inset, 16, 20, 0),
          child: CategoryChips(
            rows: state.rows,
            selectedId: state.selectedCategoryId,
            isHidden: hidden,
            onSelected: (id) => context.read<ContentBloc>().add(ContentCategorySelected(id)),
            onMore: () => _scaffoldKey.currentState?.openDrawer(),
          ),
        ),
        Expanded(child: _buildCards(state, inset)),
      ],
    );
  }

  /// Every category, as a drawer.
  Widget _categoryDrawer(ContentState state, bool Function(String id) hidden) {
    // The sidebar's own colour is 80% opaque, which reads as glass beside a
    // list and as the list showing through a drawer. The drawer gets a solid
    // floor for it to sit on.
    return Drawer(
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
            isHidden: hidden,
          ),
        ),
      ),
    );
  }

  /// The phone's inline preview: the selected channel and its guide in a short
  /// strip above the list, so the channel list keeps most of the screen.
  Widget _compactPreview(bool Function(String id) hidden) {
    final channel = _selected!;
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: SizedBox(
        height: 104,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 168,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: _PreviewBox(
                      channel: channel,
                      preview: _preview,
                      sequence: _previewSequence,
                      locked: hidden(channel.categoryId),
                    ),
                  ),
                  Positioned(
                    top: 2,
                    right: 2,
                    child: IconButton(
                      tooltip: 'Close preview',
                      onPressed: _clearSelection,
                      icon: const Icon(Icons.close, size: 15, color: Colors.white),
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black.withValues(alpha: 0.5),
                        minimumSize: const Size(26, 26),
                        padding: EdgeInsets.zero,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          channel.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.accent,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (channel.hasArchive)
                        Padding(
                          padding: const EdgeInsets.only(right: 2),
                          child: Text(
                            '${channel.archiveDuration}d',
                            style: const TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 10,
                            ),
                          ),
                        ),
                      TextButton.icon(
                        onPressed: () => _play(channel),
                        icon: const Icon(Icons.play_arrow, size: 16),
                        label: const Text('Watch', style: TextStyle(fontSize: 11.5)),
                        style: TextButton.styleFrom(
                          foregroundColor: palette.accent,
                          minimumSize: const Size(0, 28),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                      ),
                    ],
                  ),
                  Expanded(
                    child: _GuideList(epg: _epg, loading: _loadingEpg),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The chosen channel, in a column beside the cards.
  Widget _detailsPanel({required bool Function(String id) hidden}) {
    final channel = _selected;
    final startOver = channel == null ? null : _startOverUrl(channel);
    return _DetailsPanel(
      width: WindowClass.of(context).isExpanded ? 346 : 280,
      channel: channel,
      epg: _epg,
      loading: _loadingEpg,
      preview: _preview,
      previewSequence: _previewSequence,
      locked: channel != null && hidden(channel.categoryId),
      onPlay: channel == null ? null : () => _play(channel),
      onStartOver: startOver == null || startOver.isEmpty
          ? null
          : () => _startOver(channel!, startOver),
    );
  }

  /// Drops the selection and the preview, returning the compact layout to the
  /// channel list.
  void _clearSelection() {
    _selectDebounce?.cancel();
    _selection++;
    _stopPreview();
    setState(() {
      _selected = null;
      _epg = const [];
      _loadingEpg = false;
    });
  }

  /// What stands in for the channels while there are none to show.
  Widget? _noChannels(ContentState state) {
    if (state.loading && state.rows.isEmpty) {
      return const LoadingBlock(message: 'Loading channels...');
    }
    if (state.error != null && state.rows.isEmpty) {
      return ErrorBlock(
        message: state.error!,
        onRetry: () => context.read<ContentBloc>().add(const ContentRefreshed()),
      );
    }
    if (state.channels.isEmpty) {
      return const EmptyBlock(message: 'No channels in this category.', icon: Icons.tv_off);
    }
    return null;
  }

  Widget _buildCards(ContentState state, double inset) {
    final instead = _noChannels(state);
    if (instead != null) return instead;
    final isHidden = context.read<SettingsBloc>().state.isHidden;
    return GridView.builder(
      // A new category starts at its top rather than where the last one was.
      key: PageStorageKey('channels-${state.selectedCategoryId}'),
      padding: EdgeInsets.fromLTRB(inset, 18, 20, 24),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 272,
        mainAxisExtent: ChannelCard.heightOf(context),
        mainAxisSpacing: 14,
        crossAxisSpacing: 14,
      ),
      itemCount: state.channels.length,
      itemBuilder: (context, index) {
        final channel = state.channels[index];
        return ChannelCard(
          key: ValueKey(channel.streamId),
          channel: channel,
          guide: _guide,
          selected: _selected?.streamId == channel.streamId,
          locked: isHidden(channel.categoryId),
          favorite: state.favorites.contains('${channel.streamId}'),
          onToggleFavorite: () =>
              context.read<ContentBloc>().add(ContentFavoriteToggled(channel.streamId)),
          onTap: () => _select(channel),
          onLongPress: () => _play(channel),
        );
      },
    );
  }

  Widget _buildList(ContentState state) {
    final instead = _noChannels(state);
    if (instead != null) return instead;
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: state.channels.length,
      itemBuilder: (context, index) {
        final channel = state.channels[index];
        return ChannelRow(
          name: channel.name,
          image: channel.icon,
          number: channel.num == 0 ? index + 1 : channel.num,
          selected: _selected?.streamId == channel.streamId,
          locked: context.read<SettingsBloc>().state.isHidden(channel.categoryId),
          favorite: state.favorites.contains('${channel.streamId}'),
          onToggleFavorite: () =>
              context.read<ContentBloc>().add(ContentFavoriteToggled(channel.streamId)),
          onTap: () => _select(channel),
          onLongPress: () => _play(channel),
          trailing: channel.hasArchive
              ? Padding(
                  padding: EdgeInsets.only(right: 4),
                  child: Tooltip(
                    message: 'Catch up available',
                    child: Icon(Icons.history, size: 15, color: AppPalette.of(context).accent),
                  ),
                )
              : null,
        );
      },
    );
  }
}

class _DetailsPanel extends StatelessWidget {
  const _DetailsPanel({
    required this.channel,
    required this.epg,
    required this.loading,
    required this.preview,
    required this.previewSequence,
    required this.locked,
    required this.onPlay,
    required this.onStartOver,
    required this.width,
  });

  final double width;
  final Channel? channel;
  final List<EpgProgram> epg;
  final bool loading;
  final PlayerBloc? preview;

  /// Increments each time a stream is opened into [preview].
  final int previewSequence;

  /// True when the channel sits behind parental control; it is not previewed.
  final bool locked;
  final VoidCallback? onPlay;

  /// Null when what is on now cannot be watched from its beginning.
  final VoidCallback? onStartOver;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final channel = this.channel;
    if (channel == null) {
      return SizedBox(
        width: width,
        child: const EmptyBlock(
          message: 'Pick a channel to see what is on.',
          icon: Icons.live_tv,
        ),
      );
    }
    final at = epg.indexWhere((program) => program.isNow);
    final now = at < 0 || epg[at].title.isEmpty ? null : epg[at];
    final detail = [
      if (now != null) '${channel.name}, until ${clockOf(now.end)}',
      if (channel.hasArchive) 'Catch up: ${channel.archiveDuration} days',
    ];
    return Container(
      width: width,
      padding: const EdgeInsets.fromLTRB(4, 14, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PreviewBox(
            channel: channel,
            preview: preview,
            sequence: previewSequence,
            locked: locked,
          ),
          const SizedBox(height: 16),
          Text(
            now?.title ?? channel.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 24,
              height: 1.15,
              fontWeight: FontWeight.w900,
            ),
          ),
          for (final line in detail)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                line,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.muted,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          const SizedBox(height: 16),
          Row(
            children: [
              Flexible(
                child: PillButton(
                  label: 'Watch',
                  icon: Icons.play_arrow_rounded,
                  primary: true,
                  onPressed: onPlay,
                ),
              ),
              if (onStartOver != null) ...[
                const SizedBox(width: 10),
                Flexible(child: PillButton(label: 'Start over', onPressed: onStartOver)),
              ],
            ],
          ),
          const SizedBox(height: 20),
          const Text(
            'On this channel',
            style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Expanded(child: _GuideList(epg: epg, loading: loading, plain: true)),
        ],
      ),
    );
  }
}

/// Inline preview of the selected channel.
///
/// Plays the live stream when it starts, and falls back to a "nothing on air"
/// card when the channel cannot be opened — an empty black box reads as a bug,
/// a message does not.
class _PreviewBox extends StatefulWidget {
  const _PreviewBox({
    required this.channel,
    required this.preview,
    this.sequence = 0,
    this.locked = false,
  });

  final Channel channel;
  final PlayerBloc? preview;

  /// Changes every time a stream is opened, even on the same channel.
  final int sequence;

  /// Locked channels are never previewed; they show a padlock card instead.
  final bool locked;

  @override
  State<_PreviewBox> createState() => _PreviewBoxState();
}

class _PreviewBoxState extends State<_PreviewBox> {
  Timer? _giveUp;
  bool _timedOut = false;

  @override
  void initState() {
    super.initState();
    _arm();
  }

  @override
  void didUpdateWidget(covariant _PreviewBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    final channelChanged = oldWidget.channel.streamId != widget.channel.streamId;
    final blocChanged = !identical(oldWidget.preview, widget.preview);
    final restarted = oldWidget.sequence != widget.sequence;
    if (channelChanged || blocChanged || restarted) {
      // A fresh stream gets a fresh grace period — otherwise a channel that
      // timed out once would show the offline card the next time it is opened.
      _timedOut = false;
      _arm();
    }
  }

  @override
  void dispose() {
    _giveUp?.cancel();
    super.dispose();
  }

  /// A stream that never reports playback is treated as off air.
  void _arm() {
    _giveUp?.cancel();
    if (widget.preview == null) return;
    _giveUp = Timer(playerStartupGrace, () {
      if (!mounted) return;
      // Playback may have started while the timer ran; only flag the channel if
      // it never did.
      if (widget.preview?.state.playing ?? false) return;
      setState(() => _timedOut = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final bloc = widget.preview;
    if (widget.locked) return _OfflinePreview(channel: widget.channel, locked: true);
    if (bloc == null) return _OfflinePreview(channel: widget.channel);

    return BlocBuilder<PlayerBloc, PlayerState>(
      bloc: bloc,
      // [state] is only read for these three; the position libmpv reports
      // several times a second must not rebuild the preview — and with it the
      // video surface — for as long as a channel is playing.
      buildWhen: (previous, current) =>
          previous.playing != current.playing ||
          previous.error != current.error ||
          previous.volume != current.volume,
      builder: (context, state) {
        final unavailable = state.error != null || (_timedOut && !state.playing);
        final live = state.playing && !unavailable;
        return ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (live)
                  Video(
                    controller: bloc.controller,
                    controls: NoVideoControls,
                    fill: Colors.black,
                  )
                else if (unavailable)
                  _OfflinePreview(channel: widget.channel)
                else
                  const ColoredBox(
                    color: Colors.black,
                    child: Center(
                      child: SizedBox(
                        width: 26,
                        height: 26,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      ),
                    ),
                  ),
                if (live)
                  Positioned(
                    right: 6,
                    bottom: 6,
                    child: _PreviewButton(
                      icon: state.volume == 0 ? Icons.volume_off : Icons.volume_up,
                      tooltip: state.volume == 0 ? 'Unmute preview' : 'Mute preview',
                      onTap: () {
                        final volume = context.read<SettingsBloc>().state.volume;
                        bloc.add(PlayerVolumeSet(state.volume == 0 ? volume : 0));
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Placeholder shown when there is nothing to preview on a channel.
class _OfflinePreview extends StatelessWidget {
  const _OfflinePreview({required this.channel, this.locked = false});

  final Channel channel;

  /// Shows the parental-control wording rather than the off-air one.
  final bool locked;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (channel.icon.isNotEmpty)
              Opacity(
                opacity: 0.18,
                child: SmartImage(path: channel.icon, fallbackText: channel.name),
              ),
            ColoredBox(
              color: Colors.black.withValues(alpha: 0.4),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    locked ? Icons.lock_outline : Icons.tv_off,
                    size: 24,
                    color: AppColors.textMuted,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    locked ? 'Locked channel' : 'Nothing on air right now',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    locked ? 'Press Watch and enter your PIN.' : 'Check back later.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.textMuted, fontSize: 10.5),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Small translucent button used on top of the preview video.
class _PreviewButton extends StatelessWidget {
  const _PreviewButton({required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black.withValues(alpha: 0.55),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Icon(icon, size: 16, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

/// Programme guide list, scrolled to whichever programme is on air.
class _GuideList extends StatefulWidget {
  const _GuideList({required this.epg, required this.loading, this.plain = false});

  final List<EpgProgram> epg;
  final bool loading;

  /// Time and title on one line each, for the roomy column of a window, instead
  /// of the phone strip's cards.
  final bool plain;

  @override
  State<_GuideList> createState() => _GuideListState();
}

class _GuideListState extends State<_GuideList> {
  /// Roughly one card plus its margin, used to reach the on-air row before the
  /// list has laid it out.
  double get _rowEstimate => widget.plain ? 38 : 72;

  final _controller = ScrollController();
  final _nowKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _scrollToNow();
  }

  @override
  void didUpdateWidget(covariant _GuideList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.epg, widget.epg)) _scrollToNow();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Brings the on-air programme into view.
  ///
  /// A full-day guide usually starts at midnight, so the on-air row is often far
  /// below the fold and has never been laid out — `ensureVisible` alone cannot
  /// reach it. Jump to an estimated offset first, then fine-tune on the next
  /// frame once the rows around it exist.
  void _scrollToNow() {
    final index = widget.epg.indexWhere((program) => program.isNow);
    if (index <= 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      final target =
          (index * _rowEstimate).clamp(0.0, _controller.position.maxScrollExtent);
      _controller.jumpTo(target);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final nowRow = _nowKey.currentContext;
        if (!mounted || nowRow == null) return;
        Scrollable.ensureVisible(
          nowRow,
          alignment: 0.15,
          duration: const Duration(milliseconds: 200),
        );
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    if (widget.loading) return const LoadingBlock();
    if (widget.epg.isEmpty) {
      return const Text(
        'No programme information available for this channel.',
        style: TextStyle(color: AppColors.textMuted, fontSize: 11.5),
      );
    }
    return ListView.builder(
      controller: _controller,
      itemCount: widget.epg.length,
      itemBuilder: (context, index) {
        final program = widget.epg[index];
        final now = program.isNow;
        if (widget.plain) return _plainRow(palette, program, now: now);
        return Container(
          key: now ? _nowKey : null,
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: now
                ? palette.accent.withValues(alpha: 0.28)
                : Colors.black.withValues(alpha: 0.25),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: now ? palette.accent : AppColors.divider),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    program.hasUsableTime
                        ? '${_clock(program.start)} - ${_clock(program.end)}'
                        : 'Time unavailable',
                    style: TextStyle(
                      color: now ? palette.accent : AppColors.textMuted,
                      fontSize: 10.5,
                      fontWeight: now ? FontWeight.w700 : FontWeight.w400,
                    ),
                  ),
                  if (now) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color: AppColors.red,
                        borderRadius: BorderRadius.circular(2),
                      ),
                      child: const Text(
                        'NOW',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 8.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 3),
              Text(
                program.title.isEmpty ? 'No title' : program.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: AppColors.textPrimary, fontSize: 12),
              ),
              if (program.description.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  program.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.textMuted, fontSize: 10.5),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _plainRow(AppPalette palette, EpgProgram program, {required bool now}) {
    final style = TextStyle(
      color: now ? Colors.white : palette.muted,
      fontSize: 14,
      height: 1.3,
      fontWeight: now ? FontWeight.w800 : FontWeight.w500,
    );
    final row = Padding(
      key: now ? _nowKey : null,
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 56,
            child: Text(
              program.hasUsableTime ? _clock(program.start) : '--:--',
              style: style.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
          Expanded(
            child: Text(
              program.title.isEmpty ? 'No title' : program.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
        ],
      ),
    );
    if (program.description.isEmpty) return row;
    return Tooltip(
      message: program.description,
      waitDuration: const Duration(milliseconds: 600),
      constraints: const BoxConstraints(maxWidth: 360),
      child: row,
    );
  }

  static String _clock(DateTime date) => '${twoDigits(date.hour)}:${twoDigits(date.minute)}';
}
