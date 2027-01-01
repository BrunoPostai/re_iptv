import 'package:dio/dio.dart';

import '../../core/utils/http.dart';
import '../models/models.dart';

enum ContentKind { live, movie, series }

extension ContentKindX on ContentKind {
  String get key => switch (this) {
        ContentKind.live => 'live',
        ContentKind.movie => 'movie',
        ContentKind.series => 'series',
      };
}

class PlaylistAuth {
  final bool ok;
  final String? message;
  final bool isTrial;
  final String status;
  final String expiryDate;
  final int maxConnections;
  final String serverVersion;

  const PlaylistAuth({
    required this.ok,
    this.message,
    this.isTrial = false,
    this.status = '',
    this.expiryDate = '',
    this.maxConnections = 1,
    this.serverVersion = '',
  });

  /// Why this account has no catalogue to offer, or null when it does.
  ///
  /// The status is looked at as well as [ok]: some panels go on authenticating an
  /// expired account and answer every list with an empty one. The expiry date is
  /// not, because it is only as right as this device's clock.
  String? get rejection {
    const refused = {'expired', 'banned', 'disabled'};
    if (ok && !refused.contains(status.toLowerCase())) return null;
    if (message != null) return message;
    return status.isEmpty
        ? 'The provider refused this account.'
        : 'The provider refused this account (status: $status).';
  }

  bool get expired {
    if (expiryDate.isEmpty) return false;
    final ts = int.tryParse(expiryDate);
    if (ts == null || ts == 0) return false;
    return DateTime.fromMillisecondsSinceEpoch(ts * 1000).isBefore(DateTime.now());
  }

  DateTime? get expiryDateTime {
    final ts = int.tryParse(expiryDate);
    if (ts == null || ts == 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(ts * 1000);
  }
}

/// The provider answered, but not with this account's catalogue.
///
/// A panel that turns an account away does so with a `200 OK`, so without this an
/// expired subscription looks exactly like a playlist with nothing in it.
class SourceRejectedException implements Exception {
  const SourceRejectedException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// A source of channels/movies/series for one playlist.
///
/// Implement this interface to plug in a new backend (see `docs/EXTENDING.md`).
abstract class PlaylistSource {
  Playlist get playlist;

  Future<PlaylistAuth> authenticate();

  Future<List<Category>> categories(ContentKind kind);

  Future<List<Channel>> channels({String? categoryId});

  Future<List<Movie>> movies({String? categoryId});

  Future<List<Series>> series({String? categoryId});

  Future<SeriesInfo> seriesInfo(int seriesId);

  Future<Movie> movieInfo(int vodId);

  Future<List<EpgProgram>> shortEpg(int streamId);

  String liveUrl(Channel channel);

  String movieUrl(Movie movie);

  String episodeUrl(Episode episode);

  String? timeshiftUrl(Channel channel, DateTime start, int durationMinutes);
}

/// Xtream Codes / XUI compatible source.
class XtreamSource implements PlaylistSource {
  @override
  final Playlist playlist;
  final Dio _dio;
  final String userAgent;

  /// `default` | `m3u8` | `ts` — see the stream format setting.
  final String format;
  PlaylistAuth? lastAuth;

  XtreamSource(
    this.playlist, {
    Dio? dio,
    this.userAgent = 'IPTVPlayer/1.0',
    this.format = 'default',
  }) : _dio = dio ?? createHttpClient();

  String get _host => playlist.host.replaceAll(RegExp(r'/+$'), '');

  Future<Map<String, dynamic>> _api(Map<String, String> extra) async {
    final uri = Uri.parse('$_host/player_api.php').replace(queryParameters: {
      'username': playlist.username,
      'password': playlist.password,
      ...extra,
    });
    final res = await _dio.getUri<dynamic>(
      uri,
      options: Options(responseType: ResponseType.json, headers: {'User-Agent': userAgent}),
    );
    final data = res.data;
    if (data is Map) return Map<String, dynamic>.from(data);
    return const {};
  }

  Future<List<dynamic>> _apiList(Map<String, String> extra) async {
    final uri = Uri.parse('$_host/player_api.php').replace(queryParameters: {
      'username': playlist.username,
      'password': playlist.password,
      ...extra,
    });
    final res = await _dio.getUri<dynamic>(
      uri,
      options: Options(responseType: ResponseType.json, headers: {'User-Agent': userAgent}),
    );
    final data = res.data;
    if (data is List) return data;
    // The account envelope instead of a list is how a panel says no part-way
    // through, and text is an error page. Anything else that is not a list is how
    // some panels spell "none of these".
    if (data is Map && data['user_info'] != null) {
      throw const SourceRejectedException('The provider refused this account.');
    }
    if (data is String && data.trim().isNotEmpty) {
      throw const SourceRejectedException('The provider did not answer with a catalogue.');
    }
    return const [];
  }

  @override
  Future<PlaylistAuth> authenticate() async {
    final json = await _api(const {});
    final userInfo = Map<String, dynamic>.from((json['user_info'] as Map?) ?? const {});
    final serverInfo = Map<String, dynamic>.from((json['server_info'] as Map?) ?? const {});
    final status = (userInfo['status'] ?? '').toString();
    final auth = PlaylistAuth(
      ok: status.toLowerCase() == 'active' || (userInfo['auth']?.toString() == '1'),
      status: status,
      isTrial: userInfo['is_trial']?.toString() == '1',
      expiryDate: (userInfo['exp_date'] ?? '').toString(),
      maxConnections: int.tryParse((userInfo['max_connections'] ?? '1').toString()) ?? 1,
      serverVersion: (serverInfo['version'] ?? '').toString(),
      message: userInfo.isEmpty ? 'Unknown response' : null,
    );
    lastAuth = auth;
    return auth;
  }

  @override
  Future<List<Category>> categories(ContentKind kind) async {
    final action = switch (kind) {
      ContentKind.live => 'get_live_categories',
      ContentKind.movie => 'get_vod_categories',
      ContentKind.series => 'get_series_categories',
    };
    final raw = await _apiList({'action': action});
    return raw.whereType<Map>().map((e) => Category.fromJson(Map<String, dynamic>.from(e))).toList();
  }

  @override
  Future<List<Channel>> channels({String? categoryId}) async {
    final raw = await _apiList({
      'action': 'get_live_streams',
      if (categoryId != null && categoryId.isNotEmpty) 'category_id': categoryId,
    });
    return raw.whereType<Map>().map((e) => Channel.fromJson(Map<String, dynamic>.from(e))).toList();
  }

  @override
  Future<List<Movie>> movies({String? categoryId}) async {
    final raw = await _apiList({
      'action': 'get_vod_streams',
      if (categoryId != null && categoryId.isNotEmpty) 'category_id': categoryId,
    });
    return raw.whereType<Map>().map((e) => Movie.fromJson(Map<String, dynamic>.from(e))).toList();
  }

  @override
  Future<List<Series>> series({String? categoryId}) async {
    final raw = await _apiList({
      'action': 'get_series',
      if (categoryId != null && categoryId.isNotEmpty) 'category_id': categoryId,
    });
    return raw.whereType<Map>().map((e) => Series.fromJson(Map<String, dynamic>.from(e))).toList();
  }

  @override
  Future<Movie> movieInfo(int vodId) async {
    final json = await _api({'action': 'get_vod_info', 'vod_id': '$vodId'});
    final info = Map<String, dynamic>.from((json['info'] as Map?) ?? const {});
    final movieData = Map<String, dynamic>.from((json['movie_data'] as Map?) ?? const {});
    final base = Movie.fromJson(movieData);
    return base.copyWith(
      plot: (info['plot'] ?? info['description'] ?? '').toString(),
      cast: (info['cast'] ?? '').toString(),
      director: (info['director'] ?? '').toString(),
      genre: (info['genre'] ?? '').toString(),
      releaseDate: (info['releasedate'] ?? info['release_date'] ?? '').toString(),
      duration: (info['duration'] ?? '').toString(),
      youtubeTrailer: (info['youtube_trailer'] ?? '').toString(),
      backdropPath: info['backdrop_path']?.toString() ?? '',
      icon: (info['movie_image'] ?? base.icon).toString(),
      rating5Based: double.tryParse((info['rating'] ?? '0').toString()) ?? base.rating5Based,
    );
  }

  @override
  Future<SeriesInfo> seriesInfo(int seriesId) async {
    final json = await _api({'action': 'get_series_info', 'series_id': '$seriesId'});
    final info = Map<String, dynamic>.from((json['info'] as Map?) ?? const {});
    final episodesRaw = Map<String, dynamic>.from((json['episodes'] as Map?) ?? const {});
    final episodes = <int, List<Episode>>{};
    for (final entry in episodesRaw.entries) {
      final season = int.tryParse(entry.key) ?? 0;
      final list = (entry.value as List?)
              ?.whereType<Map>()
              .map((e) => Episode.fromJson(Map<String, dynamic>.from(e), season: season))
              .toList() ??
          const <Episode>[];
      episodes[season] = list;
    }
    final series = Series(
      seriesId: seriesId,
      name: (info['name'] ?? '').toString(),
      cover: (info['cover'] ?? '').toString(),
      plot: (info['plot'] ?? '').toString(),
      cast: (info['cast'] ?? '').toString(),
      director: (info['director'] ?? '').toString(),
      genre: (info['genre'] ?? '').toString(),
      releaseDate: (info['releaseDate'] ?? info['release_date'] ?? '').toString(),
      rating: (info['rating'] ?? '').toString(),
      rating5Based: double.tryParse((info['rating_5based'] ?? '0').toString()) ?? 0,
      backdropPath: info['backdrop_path']?.toString() ?? '',
      youtubeTrailer: (info['youtube_trailer'] ?? '').toString(),
      episodeRunTime: (info['episode_run_time'] ?? '0').toString(),
    );
    final seasons = episodes.keys.toList()..sort();
    return SeriesInfo(series: series, seasons: seasons, episodes: episodes);
  }

  /// Programme guide for one channel.
  ///
  /// `get_simple_data_table` returns the day's full listing and is what the
  /// original client asked for; `get_short_epg` carries only the current
  /// programme and the next few. Panels implement one or the other, so the full
  /// table is tried first with the short guide as a fallback — asking for the
  /// short one alone is why the panel came up empty on most channels.
  @override
  Future<List<EpgProgram>> shortEpg(int streamId) async {
    final full = await _epgListings('get_simple_data_table', streamId);
    final programs = full.isNotEmpty ? full : await _epgListings('get_short_epg', streamId);
    programs.sort((a, b) {
      if (a.hasUsableTime != b.hasUsableTime) return a.hasUsableTime ? -1 : 1;
      return a.start.compareTo(b.start);
    });
    return programs;
  }

  Future<List<EpgProgram>> _epgListings(String action, int streamId) async {
    try {
      final json = await _api({
        'action': action,
        'stream_id': '$streamId',
        // Only meaningful for get_short_epg; ignored by the full table.
        'limit': '24',
      });
      final raw = json['epg_listings'];
      if (raw is! List) return [];
      return raw
          .whereType<Map>()
          .map((e) => EpgProgram.fromJson(Map<String, dynamic>.from(e)))
          .where((program) => program.title.isNotEmpty || program.hasUsableTime)
          .toList();
    } catch (_) {
      // A channel without a guide is normal; report it as "no listings".
      return [];
    }
  }

  @override
  String liveUrl(Channel channel) {
    final ext = switch (format) {
      'm3u8' => 'm3u8',
      'ts' => 'ts',
      _ => playlist.isProtected ? 'm3u8' : 'ts',
    };
    return '$_host/live/${playlist.username}/${playlist.password}/${channel.streamId}.$ext';
  }

  @override
  String movieUrl(Movie movie) =>
      '$_host/movie/${playlist.username}/${playlist.password}/${movie.streamId}.${movie.containerExtension}';

  @override
  String episodeUrl(Episode episode) =>
      '$_host/series/${playlist.username}/${playlist.password}/${episode.id}.${episode.containerExtension}';

  @override
  /// Catch-up for the picked programme.
  ///
  /// The date/time is sent as the wall-clock value the user selected: Xtream
  /// providers expect the value in *their* guide's timezone, and the guide the
  /// user picks from is already rendered in that timezone. Converting to UTC
  /// here would shift the request by the client's offset and miss the
  /// programme.
  String? timeshiftUrl(Channel channel, DateTime start, int durationMinutes) {
    final formatted =
        '${start.year}-${two(start.month)}-${two(start.day)}:${two(start.hour)}-${two(start.minute)}';
    return '$_host/streaming/timeshift.php?username=${playlist.username}'
        '&password=${playlist.password}&stream=${channel.streamId}'
        '&start=$formatted&duration=$durationMinutes';
  }

  /// Full M3U export, useful for importing into another player.
  String m3uExportUrl({String output = 'ts'}) =>
      '$_host/get.php?username=${playlist.username}&password=${playlist.password}'
          '&type=m3u_plus&output=$output';

  static String two(int v) => v.toString().padLeft(2, '0');
}

/// Plain M3U / M3U8 playlist source.
class M3uSource implements PlaylistSource {
  @override
  final Playlist playlist;
  final Dio _dio;
  final String userAgent;

  List<Channel> _channels = const [];
  List<Movie> _movies = const [];
  final Map<int, Series> _series = {};

  /// Episodes by series, then by season.
  final Map<int, Map<int, List<Episode>>> _episodes = {};
  final Set<String> _liveGroups = {};
  final Set<String> _vodGroups = {};
  final Set<String> _seriesGroups = {};

  M3uSource(this.playlist, {Dio? dio, this.userAgent = 'IPTVPlayer/1.0'})
      : _dio = dio ?? createHttpClient();

  @override
  Future<PlaylistAuth> authenticate() async {
    final res = await _dio.getUri<String>(
      Uri.parse(playlist.url),
      options: Options(responseType: ResponseType.plain, headers: {'User-Agent': userAgent}),
    );
    final body = res.data ?? '';
    if (!body.contains('#EXTM3U')) {
      return const PlaylistAuth(ok: false, message: 'Not a valid M3U playlist');
    }
    _parse(body);
    return const PlaylistAuth(ok: true, status: 'active');
  }

  void _parse(String body) {
    final channels = <Channel>[];
    final movies = <Movie>[];
    final series = <int, Series>{};
    final episodes = <int, Map<int, List<Episode>>>{};
    var pending = <String, String>{};
    var pendingName = '';
    var index = 0;
    Duration? pendingDuration;

    for (final line in body.split(RegExp(r'\r?\n'))) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      if (trimmed.startsWith('#EXTINF')) {
        pending = _attributes(trimmed);
        pendingName = trimmed.contains(',') ? trimmed.split(',').last.trim() : '';
        pendingDuration = _duration(trimmed);
        continue;
      }
      if (trimmed.startsWith('#')) continue;

      index++;
      final group = pending['group-title'] ?? '';
      final logo = pending['tvg-logo'] ?? '';
      final tvgId = pending['tvg-id'];
      final name = pendingName.isEmpty ? 'Channel $index' : pendingName;
      final ext = _extension(trimmed);

      final episode = _isVodExtension(ext) || ext.isEmpty ? _episodeIn(name) : null;
      if (episode != null) {
        // By title rather than `tvg-id`, which playlists leave empty or give to
        // each episode; the group keeps two shows of the same name apart.
        final seriesId = _stableId('$group\n${episode.show.toLowerCase()}');
        final season = episodes.putIfAbsent(seriesId, () => {}).putIfAbsent(episode.season, () => []);
        final s = series.putIfAbsent(
          seriesId,
          () => Series(
            seriesId: seriesId,
            name: episode.show,
            cover: logo,
            categoryId: group,
          ),
        );
        season.add(Episode(
          // A number, because that is what a resume position is filed under; the
          // address it stands for is found again in [_urls].
          id: '${_stableId(trimmed)}',
          episodeNum: episode.number ?? season.length + 1,
          season: episode.season,
          title: name,
          containerExtension: ext.isEmpty ? 'mp4' : ext,
          image: s.cover,
        ));
      } else if (_isVodGroup(group) ||
          _isVodExtension(ext) ||
          (ext.isEmpty && (pendingDuration != null || _isVodPath(trimmed)))) {
        _vodGroups.add(group);
        movies.add(Movie(
          num: index,
          streamId: _stableId(trimmed),
          name: name,
          icon: logo,
          categoryId: group,
          containerExtension: ext.isEmpty ? 'mp4' : ext,
          duration: pendingDuration?.inMinutes.toString() ?? '',
        ));
      } else {
        _liveGroups.add(group);
        channels.add(Channel(
          num: index,
          name: name,
          streamId: _stableId(trimmed),
          icon: logo,
          epgChannelId: tvgId,
          categoryId: group,
        ));
      }
      pending = {};
      pendingName = '';
    }

    for (final e in episodes.entries) {
      _seriesGroups.add(series[e.key]?.categoryId ?? '');
    }
    _channels = channels;
    _movies = movies;
    _series
      ..clear()
      ..addAll(series);
    _episodes
      ..clear()
      ..addAll(episodes);
    _urls.clear();
    // Rebuild index -> url mapping.
    _rebuildUrls(body);
  }

  final Map<int, String> _urls = {};

  /// Whether the playlist has been downloaded or [restore]d, without which nothing
  /// in it has an address.
  bool get isLoaded => _urls.isNotEmpty;

  /// What [restore] needs to play the saved catalogue without the file. The
  /// addresses in it usually carry the account's password.
  Map<String, dynamic> toSaved() => {
        'urls': {for (final e in _urls.entries) '${e.key}': e.value},
        'series': [
          for (final s in _series.values)
            {
              'series': s.toJson(),
              'episodes': [
                for (final season in _episodes[s.seriesId]!.values)
                  for (final episode in season) episode.toJson(),
              ],
            },
        ],
      };

  /// Takes up what [toSaved] returned, unless the file itself has arrived meanwhile.
  void restore(Map<String, dynamic> saved) {
    if (isLoaded) return;
    final urls = {
      for (final e in (saved['urls'] as Map).entries) int.parse(e.key as String): e.value as String,
    };
    final series = <int, Series>{};
    final episodes = <int, Map<int, List<Episode>>>{};
    for (final entry in (saved['series'] as List).cast<Map<String, dynamic>>()) {
      final s = Series.fromJson(entry['series'] as Map<String, dynamic>);
      series[s.seriesId] = s;
      final seasons = episodes[s.seriesId] = {};
      for (final raw in (entry['episodes'] as List).cast<Map<String, dynamic>>()) {
        final episode = Episode.fromJson(raw, season: 0);
        seasons.putIfAbsent(episode.season, () => []).add(episode);
      }
    }
    _series.addAll(series);
    _episodes.addAll(episodes);
    _urls.addAll(urls);
  }

  void _rebuildUrls(String body) {
    for (final line in body.split(RegExp(r'\r?\n'))) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      if (trimmed.startsWith('#') && !trimmed.startsWith('#EXTINF')) continue;
      if (!trimmed.startsWith('#')) {
        _urls[_stableId(trimmed)] = trimmed;
      }
    }
  }

  static Map<String, String> _attributes(String line) {
    final map = <String, String>{};
    for (final match in RegExp(r'([\w-]+)="([^"]*)"').allMatches(line)) {
      map[match.group(1)!.toLowerCase()] = match.group(2)!;
    }
    return map;
  }

  static Duration? _duration(String line) {
    final match = RegExp(r'#EXTINF:(-?\d+)').firstMatch(line);
    if (match == null) return null;
    final seconds = int.tryParse(match.group(1)!) ?? 0;
    return seconds > 0 ? Duration(seconds: seconds) : null;
  }

  /// The file extension in [url], or empty when it has none — as live streams often
  /// do not. Only the last part of the path is looked at: every address has a dot in
  /// its host.
  static String _extension(String url) {
    final name = url.split(RegExp('[?#]')).first.split('/').last;
    final dot = name.lastIndexOf('.');
    if (dot < 0 || name.length - dot > 5) return '';
    return name.substring(dot + 1).toLowerCase();
  }

  /// Xtream panels put the kind of stream in its address.
  static bool _isVodPath(String url) => url.contains('/movie/') || url.contains('/series/');

  static bool _isVodExtension(String ext) =>
      const {'mp4', 'mkv', 'avi', 'mov', 'wmv', 'flv', 'webm', 'm4v', 'mpg', 'mpeg'}.contains(ext);

  static bool _isVodGroup(String group) {
    final g = group.toLowerCase();
    return g.contains('vod') || g.contains('movie') || g.contains('film') || g.contains('cinema');
  }

  /// The show, season and episode a name such as `Show S01E02` or
  /// `Show - Season 1 Episode 2` stands for, or null when it is not an episode.
  static ({String show, int season, int? number})? _episodeIn(String name) {
    final match = _episodeCode.firstMatch(name) ?? _episodeWords.firstMatch(name);
    if (match == null) return null;
    final show = match.group(1)!.replaceFirst(RegExp(r'[\s\-–|:._]+$'), '').trim();
    return (
      show: show.isEmpty ? name : show,
      season: int.parse(match.group(2)!),
      number: int.tryParse(match.group(3) ?? ''),
    );
  }

  static final _episodeCode =
      RegExp(r'^(.*?)s(\d{1,2})\s?e(\d{1,3})', caseSensitive: false);
  static final _episodeWords =
      RegExp(r'^(.*?)season\s?(\d+)(?:.*?episode\s?(\d+))?', caseSensitive: false);

  static int _stableId(String value) => value.hashCode & 0x7fffffff;

  @override
  Future<List<Category>> categories(ContentKind kind) async {
    final groups = switch (kind) {
      ContentKind.live => _liveGroups,
      ContentKind.movie => _vodGroups,
      ContentKind.series => _seriesGroups,
    };
    final list = groups.toList()..sort();
    return [for (final g in list) Category(id: g, name: g.isEmpty ? 'Ungrouped' : g)];
  }

  @override
  Future<List<Channel>> channels({String? categoryId}) async => _channels
      .where((c) => categoryId == null || categoryId.isEmpty || c.categoryId == categoryId)
      .toList();

  @override
  Future<List<Movie>> movies({String? categoryId}) async => _movies
      .where((m) => categoryId == null || categoryId.isEmpty || m.categoryId == categoryId)
      .toList();

  @override
  Future<List<Series>> series({String? categoryId}) async => _series.values
      .where((s) => categoryId == null || categoryId.isEmpty || s.categoryId == categoryId)
      .toList();

  @override
  Future<SeriesInfo> seriesInfo(int seriesId) async {
    final s = _series[seriesId] ??
        Series(seriesId: seriesId, name: 'Series', categoryId: '');
    final bySeason = _episodes[seriesId] ?? const <int, List<Episode>>{};
    return SeriesInfo(
      series: s,
      seasons: bySeason.keys.toList()..sort(),
      episodes: {
        for (final MapEntry(key: season, value: list) in bySeason.entries)
          season: [...list]..sort((a, b) => a.episodeNum.compareTo(b.episodeNum)),
      },
    );
  }

  /// Throws when the film is not known here, as after a [restore]: the file says
  /// nothing about it that the saved catalogue does not.
  @override
  Future<Movie> movieInfo(int vodId) async => _movies.firstWhere((m) => m.streamId == vodId);

  @override
  Future<List<EpgProgram>> shortEpg(int streamId) async => const [];

  @override
  String liveUrl(Channel channel) => _urls[channel.streamId] ?? '';

  @override
  String movieUrl(Movie movie) => _urls[movie.streamId] ?? '';

  @override
  String episodeUrl(Episode episode) =>
      episode.id.startsWith('http') ? episode.id : (_urls[int.tryParse(episode.id) ?? 0] ?? '');

  @override
  String? timeshiftUrl(Channel channel, DateTime start, int durationMinutes) => null;
}
