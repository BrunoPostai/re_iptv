import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:media_kit/media_kit.dart' hide PlayerState;
import 'package:media_kit_video/media_kit_video.dart';
import 'package:window_manager/window_manager.dart';

import '../../blocs/player_bloc.dart';
import '../../blocs/settings_bloc.dart';
import '../../core/config/app_config.dart';
import '../../core/constants.dart';
import '../../core/di/injector.dart';
import '../../core/platform/platform_window.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/models.dart';
import '../../data/repositories/content_repository.dart';
import '../../data/repositories/playlist_repository.dart';
import '../../data/sources/playlist_source.dart';
import 'player_stats.dart';
import 'player_window_controls.dart';

/// Full-screen playback surface with a custom overlay.
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({
    super.key,
    required this.item,
    this.startAt = Duration.zero,
  });

  final MediaItem item;
  final Duration startAt;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> with WindowListener {
  PlayerState? _last;
  Timer? _hideTimer;
  bool _overlayVisible = true;
  bool _fullscreen = false;

  /// Whether the window is maximised. The top bar's middle window button reads
  /// it to offer Restore rather than Maximise.
  bool _maximized = false;

  /// What is actually playing.
  ///
  /// Not [PlayerScreen.item]: an episode carries its series' other episodes in
  /// `siblings`, and stepping to the next one re-opens the stream on the same
  /// player rather than pushing another route — so the screen has to be able to
  /// move past the item it was built with.
  late MediaItem _item = widget.item;

  /// The queue this item sits in: the series it belongs to, or the item alone.
  List<MediaItem> get _queue => _item.siblings.isEmpty ? [_item] : _item.siblings;

  int get _queueIndex => _queue.indexWhere((item) => item.url == _item.url);

  bool get _hasPrevious => _queueIndex > 0;

  bool get _hasNext {
    final index = _queueIndex;
    return index >= 0 && index < _queue.length - 1;
  }

  /// The next episode's title, for the end-of-playback prompt.
  String? get _nextLabel {
    if (!_hasNext) return null;
    final next = _queue[_queueIndex + 1];
    return next.subtitle ?? next.title;
  }

  /// This screen's bloc, created on the first build and closed in [dispose]:
  /// `BlocProvider.value` hands ownership to the screen rather than keeping it.
  ///
  /// It is held here because the key handler must be able to reach it — see the
  /// note in [build].
  PlayerBloc? _bloc;

  /// Progress writes, queued one after the other: each write reads the list it is
  /// about to replace, so two in flight at once could drop an entry. Queueing
  /// also leaves the write made as this screen goes away ordered last, so the
  /// newest position is the one that lands.
  Future<void> _progressWrites = Future<void>.value();

  /// The position the last write was queued for, so that writes are spaced
  /// [progressSaveInterval] apart as playback goes.
  Duration _savedPosition = Duration.zero;

  /// Whether the mpv diagnostics read-out is on screen.
  bool _showStats = false;

  /// The last volume handed back to the settings.
  ///
  /// A stream opens at the remembered volume, so without this the opening volume
  /// would be written back on every position tick; with it, only a change — the
  /// viewer moving the slider, or muting — is remembered.
  double? _volumeWritten;

  /// The level the speaker button goes back to when it unmutes.
  ///
  /// Muting is a volume of zero, and the player writes every volume it reports
  /// back to the settings — including that zero — so the level before the click
  /// cannot be read from there afterwards. It is remembered here instead.
  double _audibleVolume = 0;

  /// Whether the window close is already being handled.
  ///
  /// Releasing the hold and asking for an ordinary close sends the close event
  /// through the window listener again; without this the handler would run
  /// twice.
  bool _closing = false;

  /// Whether the stream has been given up on for never starting.
  ///
  /// The error message explains itself for [playerErrorVisible] and then goes,
  /// leaving a spinner or a frozen frame with nothing saying why. This is what
  /// replaces it for a stream that never played at all.
  bool _unavailable = false;

  /// The last error libmpv reported.
  ///
  /// Kept past the five-second message so the "Not playing" card can still name
  /// what went wrong after the red box has gone.
  String? _lastError;

  /// Gives a newly opened stream [playerStartupGrace] to report playback.
  Timer? _startup;

  @override
  void initState() {
    super.initState();
    PlatformWindow.addListener(this);
    // The player can be opened into a window that is already maximised, so the
    // button starts out reflecting that rather than assuming a restored window.
    _syncMaximized();
    // Closing the window destroys it without unmounting this route, so the
    // write queued by [dispose] never happens and the last ten seconds of a film
    // are lost. Holding the close here is what makes a resume land exactly.
    // (Desktop only: a mobile app is not closed by a window button.)
    PlatformWindow.setPreventClose(true);
    // A phone has no window to enlarge, so the player *is* the whole screen: it
    // opens with the system bars hidden rather than asking the viewer to press
    // fullscreen first, and hands them back when it closes.
    if (PlatformWindow.isMobile) {
      _fullscreen = true;
      PlatformWindow.setFullScreen(true);
      // A film is wider than the phone is tall, so open the player sideways
      // and let it stand back up when the viewer leaves.
      PlatformWindow.setLandscape(true);
    }
    _scheduleHide();
    _armStartup();
  }

  @override
  void dispose() {
    PlatformWindow.removeListener(this);
    PlatformWindow.setPreventClose(false);
    if (PlatformWindow.isMobile) {
      PlatformWindow.setFullScreen(false);
      PlatformWindow.setLandscape(false);
    }
    _hideTimer?.cancel();
    _startup?.cancel();
    _persistProgress();
    _bloc?.close();
    super.dispose();
  }

  /// The window's close came in: save the position, then let the window go.
  ///
  /// The window is closed through the ordinary close path rather than
  /// `destroy()`. `destroy()` only posts `WM_QUIT`, and the window stays on
  /// screen until Flutter's engine has finished shutting down — measured at
  /// several seconds. Releasing the hold and asking for a normal close tears
  /// the window down in tens of milliseconds.
  @override
  void onWindowClose() async {
    // The ordinary close asked for below comes back through this listener.
    if (_closing) return;
    _closing = true;
    try {
      // Whatever happens, the window is handed back — a close held open by a
      // write that never finishes is an app that cannot be quit.
      await _flushProgress().timeout(const Duration(seconds: 2));
    } catch (_) {
      // The position is up to ten seconds stale in the worst case; that is not
      // worth refusing to close over.
    }
    await PlatformWindow.setPreventClose(false);
    await PlatformWindow.close();
  }

  /// Reads the window's current maximise state, since the player can be opened
  /// into a window that is already maximised.
  Future<void> _syncMaximized() async {
    final maximized = await PlatformWindow.isMaximized();
    if (mounted && maximized != _maximized) setState(() => _maximized = maximized);
  }

  @override
  void onWindowMaximize() {
    if (mounted) setState(() => _maximized = true);
  }

  @override
  void onWindowUnmaximize() {
    if (mounted) setState(() => _maximized = false);
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 4), () {
      // A finished stream leaves the overlay up: it carries the replay and next
      // episode buttons, and a last frame on its own says nothing.
      if (mounted && _last?.completed != true && !_unavailable) {
        setState(() => _overlayVisible = false);
      }
    });
  }

  void _showOverlay() {
    if (!_overlayVisible) setState(() => _overlayVisible = true);
    _scheduleHide();
  }

  /// Gives a newly opened stream [playerStartupGrace] to report playback.
  ///
  /// A position that moves is the signal that it started; mpv calls a stream
  /// that is still opening "playing" as well, which is why that flag alone is
  /// not enough. Playback that starts cancels this, so a film paused later is
  /// never mistaken for one that never opened.
  void _armStartup() {
    _startup?.cancel();
    _startup = Timer(playerStartupGrace, () {
      if (!mounted) return;
      final bloc = _bloc;
      if (bloc == null) return;
      final state = bloc.state;
      if (state.completed || state.position > Duration.zero) return;
      if (state.playing && !state.buffering) return;
      setState(() {
        _unavailable = true;
        // The card is inside the overlay; leaving that to fade would take the
        // explanation away with it.
        _overlayVisible = true;
      });
    });
  }

  /// Re-opens the item the player gave up on.
  void _retry() {
    final bloc = _bloc;
    if (bloc == null) return;
    setState(() {
      _unavailable = false;
      _lastError = null;
    });
    bloc.add(PlayerOpened(
      _item,
      startAt: _item.isLive ? Duration.zero : (_last?.position ?? Duration.zero),
      keepVolume: true,
    ));
    _armStartup();
    _showOverlay();
    _scheduleHide();
  }

  /// Records how far the item has been watched.
  ///
  /// Called as playback goes, not only when this screen is left: closing the
  /// window destroys it without unmounting the player's route, so a save that
  /// waited for [dispose] never happened at all and the item started from the
  /// beginning next time.
  void _persistProgress() {
    _progressWrites = _progressWrites.then<void>(
      (_) => _writeProgress(),
      // A failed write must not cancel the writes queued behind it.
      onError: (Object _) {},
    );
  }

  /// Stores resume position and marks the item as watched.
  Future<void> _writeProgress() async {
    final state = _last;
    if (state == null) return;
    final item = _item;
    if (state.duration.inSeconds < 30) return;
    final playlists = getIt<PlaylistRepository>();
    final playlist = playlists.active;
    if (playlist == null) return;

    final content = getIt<ContentRepository>();
    final progress = WatchProgress(
      id: item.kind == 'episode'
          ? ContentRepository.episodeProgressId(item.parentId, item.streamId)
          : '${item.streamId}',
      kind: item.kind,
      title: item.title,
      image: item.image ?? '',
      position: state.position,
      duration: state.duration,
      updatedAt: DateTime.now(),
      parentId: item.parentId,
      season: item.season,
      episodeNum: item.episodeNum,
      containerExtension: item.containerExtension,
    );
    if (state.completed) {
      // Watched to the end, so there is nothing left to resume: the entry goes
      // and playing it again starts the film over rather than dropping the
      // viewer on its last minute.
      await content.clearProgress(playlist, progress);
    } else {
      await content.saveProgress(playlist, progress);
    }
    if (state.completed || state.progress > 0.92) {
      // An episode counts as its series being watched, not as a film of its own.
      final (kind, id) =
          ContentRepository.watchedEntry(item.kind, item.streamId, item.parentId);
      await content.markWatched(playlist, kind, id);
    }
  }

  /// Leaves the player, saving the position first.
  ///
  /// The screen that pushed this one re-reads the resume position the moment the
  /// route pops, and a write left to the queue is still in flight by then:
  /// backing out to the film's own page and pressing play again looked like no
  /// progress had been made at all, while going back further — to the list — and
  /// opening the film again gave the write time to land and resumed properly.
  Future<void> _exit() async {
    await _flushProgress();
    if (mounted) Navigator.of(context).maybePop();
  }

  /// Queues the current position and waits for the queue to drain.
  Future<void> _flushProgress() {
    _persistProgress();
    return _progressWrites;
  }

  /// Opens the queue's [index] on this player — the next or previous episode.
  ///
  /// The item being left is saved before the new one opens: this screen is not
  /// unmounted, so nothing else would write it, and watching three episodes in a
  /// row has to leave three resume positions. The volume is left alone; see
  /// `PlayerOpened.keepVolume`.
  Future<void> _playItem(int index) async {
    final queue = _queue;
    if (index < 0 || index >= queue.length) return;
    final item = queue[index];
    if (item.url == _item.url) return;
    await _flushProgress();
    if (!mounted) return;
    final startAt = await _resumePosition(item);
    if (!mounted) return;
    setState(() {
      _item = item;
      // Nothing may be written until the new item's own state arrives, or the
      // previous episode's position would be filed under this one.
      _last = null;
      _savedPosition = Duration.zero;
      _unavailable = false;
      _lastError = null;
    });
    _bloc?.add(PlayerOpened(item, startAt: startAt, keepVolume: true));
    _armStartup();
    _showOverlay();
  }

  /// Where [item] was left off, if anywhere.
  ///
  /// Found by series, season and episode number rather than by the id the entry
  /// was filed under, which is derived from the provider's episode id.
  Future<Duration> _resumePosition(MediaItem item) async {
    if (item.kind != 'episode') return Duration.zero;
    final playlist = getIt<PlaylistRepository>().active;
    if (playlist == null) return Duration.zero;
    final progress =
        await getIt<ContentRepository>().continueWatching(playlist, ContentKind.series);
    for (final entry in progress) {
      if (entry.parentId == item.parentId &&
          entry.season == item.season &&
          entry.episodeNum == item.episodeNum) {
        return entry.position;
      }
    }
    return Duration.zero;
  }

  void _previousEpisode() => _playItem(_queueIndex - 1);

  void _nextEpisode() => _playItem(_queueIndex + 1);

  /// Starts the item over from the beginning.
  void _replay() {
    _savedPosition = Duration.zero;
    _bloc?.add(const PlayerReplayed());
    _showOverlay();
  }

  /// Mutes playback, or comes back to the level it was muted from.
  ///
  /// The settings cannot supply that level: the zero a mute produces is written
  /// back to them like any other volume, so the last audible one is kept in
  /// [_audibleVolume]. A stream that opened muted has no such level yet, and
  /// unmutes to the configured default.
  void _toggleMute() {
    final bloc = _bloc;
    if (bloc == null) return;
    final volume = bloc.state.volume;
    if (volume > 0) {
      _audibleVolume = volume;
      bloc.add(const PlayerVolumeSet(0));
    } else {
      bloc.add(PlayerVolumeSet(
        _audibleVolume > 0 ? _audibleVolume : getIt<AppConfig>().player.defaultVolume,
      ));
    }
  }

  Future<void> _toggleFullscreen() async {
    _fullscreen = !_fullscreen;
    await PlatformWindow.setFullScreen(_fullscreen);
    if (mounted) setState(() {});
  }

  /// Moves the picture [delta] from where it is now, never before the start.
  ///
  /// Shared by the arrow keys and the ten second buttons so that both agree on
  /// what a skip is, and both bring the controls back up after one.
  void _seekBy(Duration delta) {
    final bloc = _bloc;
    if (bloc == null) return;
    final target = (_last?.position ?? Duration.zero) + delta;
    bloc.add(PlayerSeeked(target.isNegative ? Duration.zero : target));
    _showOverlay();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final bloc = _bloc;
    if (bloc == null) return KeyEventResult.ignored;
    switch (_shortcutKey(event)) {
      case LogicalKeyboardKey.space:
        bloc.add(const PlayerPlayPause());
        break;
      case LogicalKeyboardKey.arrowRight:
        _seekBy(const Duration(seconds: 10));
        break;
      case LogicalKeyboardKey.arrowLeft:
        _seekBy(const Duration(seconds: -10));
        break;
      case LogicalKeyboardKey.keyF:
        _toggleFullscreen();
        break;
      case LogicalKeyboardKey.keyI:
        setState(() => _showStats = !_showStats);
        break;
      case LogicalKeyboardKey.escape:
        // Back out of the enlarged player before closing it: Esc leaves
        // fullscreen first, and only closes the player from there.
        if (_fullscreen) {
          _toggleFullscreen();
        } else {
          _exit();
        }
        break;
      default:
        return KeyEventResult.ignored;
    }
    _showOverlay();
    return KeyEventResult.handled;
  }

  /// Which key to act on for [event].
  ///
  /// The two letter shortcuts are matched on the physical key rather than the
  /// logical one. `logicalKey` follows the layout, so on a keyboard that puts a
  /// different letter or symbol where "I" and "F" sit — or with an IME active —
  /// pressing the key labelled "I" reports something else entirely, and the
  /// shortcut looks broken with nothing to hint at why. The physical key is the
  /// position actually pressed, so the shortcut holds wherever the hands are.
  LogicalKeyboardKey _shortcutKey(KeyEvent event) => switch (event.physicalKey) {
        PhysicalKeyboardKey.keyF => LogicalKeyboardKey.keyF,
        PhysicalKeyboardKey.keyI => LogicalKeyboardKey.keyI,
        _ => event.logicalKey,
      };

  @override
  Widget build(BuildContext context) {
    final settings = context.read<SettingsBloc>().state;

    // Created here rather than inside `BlocProvider.create` so that the key
    // handler can reach it. This screen builds the provider, so `State.context`
    // sits *above* it: reading the bloc from there throws for every key press,
    // which looks exactly like the keyboard doing nothing at all.
    final config = getIt<AppConfig>();
    final bloc = _bloc ??= PlayerBloc(
      settings.subtitleSize,
      volume: settings.volume,
      title: config.branding.windowTitle,
      hardwareDecoding: config.player.hardwareDecoding,
      liveTuning: config.player.liveTuning,
    )..add(PlayerOpened(widget.item, startAt: widget.startAt));

    return BlocProvider<PlayerBloc>.value(
      value: bloc,
      child: Focus(
        autofocus: true,
        onKeyEvent: _onKey,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: BlocListener<PlayerBloc, PlayerState>(
            listenWhen: (a, b) =>
                a.position != b.position ||
                a.playing != b.playing ||
                a.completed != b.completed ||
                a.error != b.error ||
                a.volume != b.volume,
            listener: (context, state) {
              _last = state;
              if (state.error != null) _lastError = state.error;
              // A position that moves is actual playback; mpv's `playing` is
              // also set while a stream is still opening. A stream that starts
              // late still takes the card down.
              if (state.completed || state.position > Duration.zero) {
                _startup?.cancel();
                _startup = null;
                if (_unavailable) {
                  setState(() => _unavailable = false);
                  _scheduleHide();
                }
              }
              // The level the speaker button unmutes to. Kept from every
              // non-zero volume, so a slider dragged to zero can be undone with
              // the same click as a muted one.
              if (state.volume > 0) _audibleVolume = state.volume;
              // The viewer changed the volume: remember it for this kind of
              // stream, so the next film or channel opens where they left this
              // one rather than back at the setting.
              if (_volumeWritten != state.volume) {
                _volumeWritten = state.volume;
                context.read<SettingsBloc>().add(VolumeChanged(state.volume));
              }
              if (state.completed) {
                _persistProgress();
                // The overlay is what carries the end-of-episode buttons, so it
                // stays up at the end rather than fading like a stale control
                // bar over a last frame.
                if (!_overlayVisible) setState(() => _overlayVisible = true);
                return;
              }
              // Written as playback goes, so that quitting the hard way — the
              // window closing, which never unmounts this route — costs at most
              // [progressSaveInterval] of the film rather than all of it.
              if (!state.isLive &&
                  (state.position - _savedPosition).abs() >= progressSaveInterval) {
                _savedPosition = state.position;
                _persistProgress();
              }
            },
            child: MouseRegion(
              onHover: (_) => _showOverlay(),
              child: Builder(
                builder: (context) => Stack(
                  fit: StackFit.expand,
                  children: [
                    // Kept out of the reactive subtree: libmpv reports position
                    // several times a second, and rebuilding the video surface
                    // on every tick is wasted work.
                    Center(
                      child: Video(
                        controller: context.read<PlayerBloc>().controller,
                        controls: NoVideoControls,
                        fill: Colors.black,
                      ),
                    ),
                    // A phone has no pointer to hover with, so the bar never came
                    // back once it faded. This layer sits above the picture and
                    // below the overlay: a tap on bare picture brings the controls
                    // up, and a tap on a control still reaches the control.
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _showOverlay,
                      ),
                    ),
                    BlocBuilder<PlayerBloc, PlayerState>(
                      buildWhen: _overlayNeedsRebuild,
                      builder: (context, state) {
                        _last = state;
                        return Stack(
                          fit: StackFit.expand,
                          children: [
                            // The player route is frameless, so this invisible
                            // strip is what allows the window to be dragged
                            // during playback. It sits above the video but below
                            // the overlay, and is translucent so the controls
                            // still receive their taps.
                            Positioned(
                              top: 0,
                              left: 0,
                              right: 0,
                              height: 34,
                              child: GestureDetector(
                                behavior: HitTestBehavior.translucent,
                                onPanStart: (_) => PlatformWindow.startDragging(),
                                onDoubleTap: () => PlatformWindow.toggleMaximize(),
                              ),
                            ),
                            // A stream that has run out of file reports itself as
                            // buffering, which turned the spinner on for good at
                            // the end of an episode.
                            if (state.buffering && !state.completed && !_unavailable)
                              const Center(
                                child: SizedBox(
                                  width: 46,
                                  height: 46,
                                  child: CircularProgressIndicator(strokeWidth: 3),
                                ),
                              ),
                            // Fades on the way out. The message takes itself down
                            // (see `playerErrorVisible`) because libmpv logs some
                            // of these for a stream that goes on to play, and an
                            // error leaving should look deliberate rather than
                            // like it was never there.
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 250),
                              child: state.error == null
                                  ? const SizedBox.shrink()
                                  : Center(
                                      key: const ValueKey('playback-error'),
                                      child: Container(
                                        padding: const EdgeInsets.all(18),
                                        decoration: BoxDecoration(
                                          color: Colors.black.withValues(alpha: 0.7),
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(color: AppColors.red),
                                        ),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(Icons.error_outline,
                                                color: AppColors.red, size: 34),
                                            const SizedBox(height: 8),
                                            ConstrainedBox(
                                              constraints:
                                                  const BoxConstraints(maxWidth: 520),
                                              child: Text(
                                                _readableError(state.error!),
                                                textAlign: TextAlign.center,
                                                style: const TextStyle(
                                                    color: Colors.white70, fontSize: 12),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                            ),
                            AnimatedOpacity(
                              opacity: _overlayVisible ? 1 : 0,
                              duration: const Duration(milliseconds: 200),
                              child: IgnorePointer(
                                ignoring: !_overlayVisible,
                                child: _Overlay(
                                  state: state,
                                  onBack: _exit,
                                  onToggleFullscreen: _toggleFullscreen,
                                  fullscreen: _fullscreen,
                                  maximized: _maximized,
                                  onToggleMaximize: PlatformWindow.toggleMaximize,
                                  subtitleSize: settings.subtitleSize,
                                  statsVisible: _showStats,
                                  onToggleStats: () =>
                                      setState(() => _showStats = !_showStats),
                                  onPrevious: _hasPrevious ? _previousEpisode : null,
                                  onNext: _hasNext ? _nextEpisode : null,
                                  nextLabel: _nextLabel,
                                  onReplay: _replay,
                                  onSeek: _seekBy,
                                  onToggleMute: _toggleMute,
                                  unavailable: _unavailable,
                                  lastError: _lastError,
                                  onRetry: _retry,
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    if (_showStats)
                      Positioned(
                        top: 46,
                        right: 14,
                        child: PlayerStatsOverlay(
                          player: context.read<PlayerBloc>().player,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Whether a new player state has to rebuild the overlay.
///
/// A live stream has no scrubber, so the position ticks libmpv emits several
/// times a second are ignored — otherwise the overlay would rebuild
/// continuously for the whole time a channel is playing.
bool _overlayNeedsRebuild(PlayerState previous, PlayerState current) {
  if (previous == current) return false;
  // libmpv reports the position several times a second. Only the scrubber and the
  // elapsed-time label draw it, and those read the state through
  // [_PositionBuilder] below, so a tick no longer repaints the whole overlay.
  return previous.copyWith(position: current.position) != current;
}

/// Rebuilds [builder] when the playback position or duration changes.
///
/// The overlay itself ignores position ticks (see [_overlayNeedsRebuild]), so the
/// two widgets that do draw the position read it through here: a tick then
/// repaints two widgets instead of every control on screen.
class _PositionBuilder extends StatelessWidget {
  const _PositionBuilder({required this.builder});

  final Widget Function(BuildContext context, PlayerState current) builder;

  @override
  Widget build(BuildContext context) => BlocBuilder<PlayerBloc, PlayerState>(
        buildWhen: (previous, current) =>
            previous.position != current.position || previous.duration != current.duration,
        builder: builder,
      );
}

class _Overlay extends StatelessWidget {
  const _Overlay({
    required this.state,
    required this.onBack,
    required this.onToggleFullscreen,
    required this.fullscreen,
    required this.maximized,
    required this.onToggleMaximize,
    required this.subtitleSize,
    required this.statsVisible,
    required this.onToggleStats,
    required this.onPrevious,
    required this.onNext,
    required this.nextLabel,
    required this.onReplay,
    required this.onSeek,
    required this.onToggleMute,
    required this.unavailable,
    required this.lastError,
    required this.onRetry,
  });

  final PlayerState state;
  final VoidCallback onBack;
  final VoidCallback onToggleFullscreen;
  final bool fullscreen;

  /// Whether the window is maximised, which the top bar's window buttons read
  /// to offer Restore rather than Maximise.
  final bool maximized;
  final VoidCallback onToggleMaximize;
  final int subtitleSize;
  final bool statsVisible;
  final VoidCallback onToggleStats;

  /// Null when there is no episode either side of this one — a film, or the
  /// first or last of a series.
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final String? nextLabel;
  final VoidCallback onReplay;

  /// Relative seek, in the direction of the sign — what the ten second buttons
  /// ask for where there is no arrow key to press.
  final ValueChanged<Duration> onSeek;

  /// Mutes, or comes back to the level before the mute.
  final VoidCallback onToggleMute;

  /// Whether the stream never reported playback; see [_armStartup].
  final bool unavailable;

  /// The last error libmpv reported, for the "Not playing" card.
  final String? lastError;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final bloc = context.read<PlayerBloc>();
    final item = state.item;

    return Column(
      children: [
        GestureDetector(
          // The player route is frameless, so the overlay's top bar doubles as
          // the window's drag handle (and double-click still maximises).
          behavior: HitTestBehavior.opaque,
          onPanStart: (_) => PlatformWindow.startDragging(),
          onDoubleTap: () => PlatformWindow.toggleMaximize(),
          child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [Colors.black.withValues(alpha: 0.8), Colors.transparent],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
          padding: const EdgeInsets.fromLTRB(8, 8, 12, 22),
          child: Row(
            children: [
              IconButton(
                onPressed: onBack,
                icon: const Icon(Icons.arrow_back, color: Colors.white),
                tooltip: 'Back',
              ),
              Expanded(
                child: Text(
                  item?.title ?? '',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              // The player covers the window's title bar and draws none of its
              // own, so minimising, maximising and closing the app have to live
              // here or not at all. Mobile has no such window: its X leaves the
              // player, the same as Back.
              if (PlatformWindow.isDesktop)
                PlayerWindowControls(
                  maximized: maximized,
                  onToggleMaximize: onToggleMaximize,
                  onMinimize: PlatformWindow.minimize,
                  onClose: PlatformWindow.close,
                )
              else
                IconButton(
                  onPressed: onBack,
                  icon: const Icon(Icons.close, color: Colors.white),
                  tooltip: 'Close player',
                ),
            ],
          ),
        ),
        ),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => bloc.add(const PlayerControlsToggled()),
            child: Center(
              // The end of a stream used to leave a last frame, a play button
              // that did nothing (libmpv has no file left to play), and — when
              // mpv called itself buffering as it ran out — a spinner for ever.
              child: state.completed
                  ? _FinishedCard(
                      title: item?.title,
                      subtitle: item?.subtitle,
                      nextLabel: nextLabel,
                      onReplay: onReplay,
                      onNext: onNext,
                    )
                  : unavailable
                      ? _UnavailableCard(
                          message: lastError,
                          onRetry: onRetry,
                          onClose: onBack,
                        )
                      : _Transport(
                          state: state,
                          onSeek: onSeek,
                          onPlayPause: () => bloc.add(const PlayerPlayPause()),
                          onReplay: onReplay,
                          onPrevious: onPrevious,
                          onNext: onNext,
                        ),
            ),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [Colors.transparent, Colors.black.withValues(alpha: 0.85)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!state.isLive)
                _PositionBuilder(
                  builder: (context, current) => Column(
                    children: [
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3,
                          activeTrackColor: palette.accent,
                          inactiveTrackColor: Colors.white24,
                          thumbColor: palette.accent,
                          overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                        ),
                        child: Slider(
                          value: current.progress.clamp(0.0, 1.0),
                          onChanged: (value) => bloc.add(PlayerSeeked(
                            Duration(
                              milliseconds: (current.duration.inMilliseconds * value).round(),
                            ),
                          )),
                        ),
                      ),
                      Row(
                        children: [
                          Text(
                            formatDuration(current.position),
                            style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                          ),
                          const Spacer(),
                          Text(
                            formatDuration(current.duration),
                            style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                          ),
                        ],
                      ),
                    ],
                  ),
                )
              else
                const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.circle, color: AppColors.red, size: 8),
                    SizedBox(width: 6),
                    Text(
                      'LIVE',
                      style: TextStyle(
                        color: AppColors.red,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 2),
              SizedBox(
                width: 240,
                height: 44,
                child: TextButton.icon(
                  onPressed: () => _showOptionsSheet(context),
                  icon: const Icon(Icons.audiotrack, size: 20, color: Colors.white),
                  label: const Text(
                    'Audio & Subtitles',
                    style: TextStyle(color: Colors.white, fontSize: 14),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _showOptionsSheet(BuildContext context) {
    final bloc = context.read<PlayerBloc>();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _PlaybackSheet(
        bloc: bloc,
        statsVisible: statsVisible,
        onToggleStats: onToggleStats,
        fullscreen: fullscreen,
        onToggleFullscreen: onToggleFullscreen,
      ),
    );
  }
}

/// The Audio, Subtitles and Speed sheet, plus volume.
class _PlaybackSheet extends StatefulWidget {
  const _PlaybackSheet({
    required this.bloc,
    required this.statsVisible,
    required this.onToggleStats,
    required this.fullscreen,
    required this.onToggleFullscreen,
  });

  final PlayerBloc bloc;
  final bool statsVisible;
  final VoidCallback onToggleStats;
  final bool fullscreen;
  final VoidCallback onToggleFullscreen;

  @override
  State<_PlaybackSheet> createState() => _PlaybackSheetState();
}

class _PlaybackSheetState extends State<_PlaybackSheet> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Align(
      alignment: Alignment.bottomCenter,
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF0B1626),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
            border: Border(top: BorderSide(color: palette.accent.withValues(alpha: 0.4))),
          ),
          child: BlocBuilder<PlayerBloc, PlayerState>(
            bloc: widget.bloc,
            builder: (context, state) => SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 8),
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 8, 0),
                    child: Row(
                      children: [
                        const Text(
                          'Audio & Subtitles',
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'Close',
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.close, size: 20, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  _tabs(palette),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(context).height * 0.42,
                    ),
                    child: _body(state, palette),
                  ),
                  const Divider(height: 1, color: Color(0x1FFFFFFF)),
                  _volume(state, palette),
                  _footer(palette),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _tabs(AppPalette palette) {
    const labels = ['Audio', 'Subtitles', 'Speed'];
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 10),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _tab = i),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: i == _tab ? palette.accent : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    labels[i],
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: i == _tab ? inkOn(palette.accent) : AppColors.textMuted,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _body(PlayerState state, AppPalette palette) {
    if (_tab == 2) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
          for (final rate in const [0.5, 0.75, 1.0, 1.25, 1.5, 2.0])
            GestureDetector(
              onTap: () {
                widget.bloc.add(PlayerSpeedSet(rate));
                Navigator.of(context).pop();
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: state.rate == rate
                      ? palette.accent.withValues(alpha: 0.18)
                      : Colors.white.withValues(alpha: 0.06),
                  border: Border.all(
                    color: state.rate == rate ? palette.accent : AppColors.divider,
                  ),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  rate == 1 ? 'Normal' : '${rate}x',
                  style: TextStyle(
                    color: state.rate == rate ? palette.accent : AppColors.textPrimary,
                    fontSize: 12.5,
                  ),
                ),
              ),
            ),
        ],
        ),
      );
    }

    final rows = <Widget>[];
    if (_tab == 0) {
      for (final track in state.tracks.audio.where(
        (track) => track.id != 'auto' && track.id != 'no',
      )) {
        rows.add(_trackRow(
          title: track.title ?? track.language ?? track.id,
          subtitle: track.language ?? '',
          selected: state.audioTrack?.id == track.id,
          onTap: () {
            widget.bloc.add(PlayerAudioSelected(track));
            Navigator.of(context).pop();
          },
          palette: palette,
        ));
      }
    } else {
      rows.add(_trackRow(
        title: 'Off',
        subtitle: '',
        selected: state.subtitleTrack == null ||
            state.subtitleTrack?.id == SubtitleTrack.no().id,
        onTap: () {
          widget.bloc.add(PlayerSubtitleSelected(SubtitleTrack.no()));
          Navigator.of(context).pop();
        },
        palette: palette,
      ));
      for (final track in state.tracks.subtitle.where(
        (track) => track.id != 'auto' && track.id != 'no',
      )) {
        rows.add(_trackRow(
          title: track.title ?? track.language ?? track.id,
          subtitle: track.language ?? '',
          selected: state.subtitleTrack?.id == track.id,
          onTap: () {
            widget.bloc.add(PlayerSubtitleSelected(track));
            Navigator.of(context).pop();
          },
          palette: palette,
        ));
      }
    }

    if (rows.isEmpty) {
      return const Padding(
        padding: EdgeInsets.fromLTRB(20, 14, 20, 18),
        child: Text(
          'No tracks reported by the stream.',
          style: TextStyle(color: AppColors.textMuted, fontSize: 12),
        ),
      );
    }
    return ListView(shrinkWrap: true, children: rows);
  }

  Widget _trackRow({
    required String title,
    required String subtitle,
    required bool selected,
    required VoidCallback onTap,
    required AppPalette palette,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 13.5,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                  if (subtitle.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        subtitle,
                        style: const TextStyle(color: AppColors.textMuted, fontSize: 11.5),
                      ),
                    ),
                ],
              ),
            ),
            if (selected)
              Icon(Icons.check_circle, color: palette.accent, size: 18)
            else
              const SizedBox(width: 18),
          ],
        ),
      ),
    );
  }

  Widget _volume(PlayerState state, AppPalette palette) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 16, 0),
      child: Row(
        children: [
          IconButton(
            tooltip: state.volume == 0 ? 'Unmute' : 'Mute',
            onPressed: () => widget.bloc.add(PlayerVolumeSet(state.volume == 0 ? 45 : 0)),
            icon: Icon(
              state.volume == 0 ? Icons.volume_off : Icons.volume_up,
              size: 20,
              color: AppColors.textMuted,
            ),
          ),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 2,
                activeTrackColor: palette.accent,
                inactiveTrackColor: Colors.white24,
                thumbColor: palette.accent,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
              ),
              child: Slider(
                value: state.volume.clamp(0, 100),
                max: 100,
                onChanged: (value) => widget.bloc.add(PlayerVolumeSet(value)),
              ),
            ),
          ),
          SizedBox(
            width: 40,
            child: Text(
              '${state.volume.round()}%',
              textAlign: TextAlign.right,
              style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _footer(AppPalette palette) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
        TextButton.icon(
          onPressed: () {
            Navigator.of(context).pop();
            widget.onToggleStats();
          },
          icon: Icon(
            Icons.speed,
            size: 16,
            color: widget.statsVisible ? palette.accent : AppColors.textMuted,
          ),
          label: Text(
            widget.statsVisible ? 'Hide stats' : 'Playback stats',
            style: TextStyle(
              color: widget.statsVisible ? palette.accent : AppColors.textMuted,
              fontSize: 12,
            ),
          ),
        ),
        if (PlatformWindow.isDesktop)
          TextButton.icon(
            onPressed: () {
              Navigator.of(context).pop();
              widget.onToggleFullscreen();
            },
            icon: Icon(
              widget.fullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
              size: 16,
              color: AppColors.textMuted,
            ),
            label: Text(
              widget.fullscreen ? 'Exit fullscreen' : 'Fullscreen',
              style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

/// The centre of the Netflix-style overlay: skip back, play/pause, skip on.
class _Transport extends StatelessWidget {
  const _Transport({
    required this.state,
    required this.onSeek,
    required this.onPlayPause,
    required this.onReplay,
    this.onPrevious,
    this.onNext,
  });

  final PlayerState state;
  final ValueChanged<Duration> onSeek;
  final VoidCallback onPlayPause;
  final VoidCallback onReplay;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onPrevious != null)
          _RoundIcon(
            icon: Icons.skip_previous,
            tooltip: 'Previous episode',
            size: 64,
            onTap: onPrevious!,
          ),
        if (!state.isLive)
          _RoundIcon(
            icon: Icons.replay_10,
            tooltip: 'Back 10 seconds',
            size: 64,
            onTap: () => onSeek(const Duration(seconds: -10)),
          ),
        const SizedBox(width: 24),
        _RoundIcon(
          icon: state.completed
              ? Icons.replay
              : (state.playing ? Icons.pause : Icons.play_arrow),
          tooltip: state.completed
              ? 'Play again'
              : (state.playing ? 'Pause' : 'Play'),
          size: 92,
          filled: true,
          onTap: state.completed ? onReplay : onPlayPause,
        ),
        const SizedBox(width: 24),
        if (!state.isLive)
          _RoundIcon(
            icon: Icons.forward_10,
            tooltip: 'Forward 10 seconds',
            size: 64,
            onTap: () => onSeek(const Duration(seconds: 10)),
          ),
        if (onNext != null)
          _RoundIcon(
            icon: Icons.skip_next,
            tooltip: 'Next episode',
            size: 64,
            onTap: onNext!,
          ),
      ],
    );
  }
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.size = 46,
    this.filled = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final double size;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onTap,
      tooltip: tooltip,
      icon: Icon(icon, color: Colors.white),
      iconSize: size * 0.5,
      style: IconButton.styleFrom(
        fixedSize: Size(size, size),
        backgroundColor: filled ? Colors.black.withValues(alpha: 0.45) : Colors.transparent,
        side: filled ? const BorderSide(color: Colors.white70) : null,
        shape: const CircleBorder(),
      ),
    );
  }
}

/// libmpv quotes the stream URL in its messages, and an Xtream live URL puts the
/// account's username and password in the path. The viewer only needs to know it
/// failed, not read their credentials back at them — or into a screenshot.
String _readableError(String message) =>
    message.replaceAll(RegExp(r'https?://\S+'), 'the stream');

/// The panel both of the player's centred messages sit on.
class _PlayerPanel extends StatelessWidget {
  const _PlayerPanel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      // A phone has less room than the panel asks for; the margin is what keeps
      // it off the edges there.
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: palette.panel,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: palette.accent.withValues(alpha: 0.28)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.45),
                blurRadius: 28,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 26, 28, 24),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// The circular mark at the top of a player card.
class _PanelBadge extends StatelessWidget {
  const _PanelBadge({
    required this.icon,
    required this.color,
    required this.iconColor,
  });

  final IconData icon;
  final Color color;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 62,
      height: 62,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        shape: BoxShape.circle,
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Icon(icon, size: 34, color: iconColor),
    );
  }
}

/// Shown when a stream never reported playback.
///
/// The red libmpv message explains itself for [playerErrorVisible] and then
/// goes. This is what is left instead of a spinner over a dead stream, and it
/// carries the last message so the reason is still there.
class _UnavailableCard extends StatelessWidget {
  const _UnavailableCard({
    required this.message,
    required this.onRetry,
    required this.onClose,
  });

  final String? message;
  final VoidCallback onRetry;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final detail = message?.trim();
    final text = detail == null || detail.isEmpty
        ? 'The stream did not start. Check your connection, then try again.'
        : _readableError(detail);
    return _PlayerPanel(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const _PanelBadge(
            icon: Icons.wifi_off_rounded,
            color: AppColors.textMuted,
            iconColor: AppColors.textMuted,
          ),
          const SizedBox(height: 16),
          const Text(
            'Not playing',
            style: TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Text(
              text,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.textMuted,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ),
          const SizedBox(height: 22),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              _CardAction(
                icon: Icons.refresh_rounded,
                label: 'Try again',
                primary: true,
                onTap: onRetry,
              ),
              _CardAction(
                icon: Icons.arrow_back_rounded,
                label: 'Close',
                primary: false,
                onTap: onClose,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// What the end of a stream shows.
///
/// Replaying at the end is not the same as pressing play: libmpv is sitting on
/// its last frame with nothing left to play, so the button sends
/// [PlayerReplayed], which seeks back to the start first.
class _FinishedCard extends StatelessWidget {
  const _FinishedCard({
    required this.title,
    required this.subtitle,
    required this.nextLabel,
    required this.onReplay,
    required this.onNext,
  });

  /// What just finished, as the overlay names it.
  final String? title;
  final String? subtitle;

  /// The episode after this one, as the player listed it.
  final String? nextLabel;
  final VoidCallback onReplay;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final next = onNext;
    final label = nextLabel;
    final name = title;
    final line = subtitle;

    return _PlayerPanel(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _PanelBadge(
            icon: Icons.check_rounded,
            color: palette.accent,
            iconColor: palette.accentBright,
          ),
          const SizedBox(height: 16),
                const Text(
                  'Finished',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                  ),
                ),
                if (name != null && name.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: palette.accentBright,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                if (line != null && line.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    line,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
                  ),
                ],
                if (label != null) ...[
                  const SizedBox(height: 14),
                  Text(
                    'Up next: $label',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
                  ),
                ],
                const SizedBox(height: 22),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    _CardAction(
                      icon: Icons.replay_rounded,
                      label: 'Play again',
                      primary: true,
                      onTap: onReplay,
                    ),
                    if (next != null)
                      _CardAction(
                        icon: Icons.skip_next_rounded,
                        label: 'Next episode',
                        primary: false,
                        onTap: next,
                      ),
                  ],
                ),
        ],
      ),
    );
  }
}

/// A labelled button for the end-of-stream card, filled for the action the
/// viewer most likely wants and outlined for the other.
class _CardAction extends StatelessWidget {
  const _CardAction({
    required this.icon,
    required this.label,
    required this.primary,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool primary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final size = const Size(150, 46);
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
    final text = Text(
      label,
      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
    );
    if (primary) {
      return ElevatedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 18),
        label: text,
        style: ElevatedButton.styleFrom(
          backgroundColor: palette.accent,
          foregroundColor: inkOn(palette.accent),
          elevation: 0,
          minimumSize: size,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          shape: shape,
        ),
      );
    }
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 18),
      label: text,
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        minimumSize: size,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        side: BorderSide(color: palette.accent.withValues(alpha: 0.55)),
        shape: shape,
      ),
    );
  }
}