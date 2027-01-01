// Checks the programme guide against a real playlist, through the same
// `XtreamSource` the app uses.
//
// Prints channel names, programme titles and times only. Never prints the
// playlist URL, username or password.
//
// Usage (from the `app` directory):
//   dart run tool/epg_check.dart [box-directory] [limit]
//
// The default box directory is this app's data folder on Windows. It must
// contain the settings box (`hive-re-iptv-box`) and the content box for the
// active playlist, i.e. the app must have synced that playlist at least once.
//
// The playlist's login is sealed by Windows, so this has to run as the Windows
// user the app runs as.

// ignore_for_file: avoid_print

import 'dart:convert';
import 'dart:io';

import 'package:hive/hive.dart';
import 'package:re_iptv/core/constants.dart';
import 'package:re_iptv/data/models/models.dart';
import 'package:re_iptv/data/sources/playlist_source.dart';
import 'package:re_iptv/data/storage/secret_codec.dart';
import 'package:re_iptv/data/storage/secret_protector.dart';

String _clock(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// What the panel actually answered for a channel with no programmes.
///
/// An empty guide and a failed request both reach the app as "no listings";
/// this asks the endpoints again so the two can be told apart.
Future<void> _diagnose(Playlist playlist, int streamId, String action) async {
  final uri = Uri.parse('${playlist.host.replaceAll(RegExp(r'/+$'), '')}/player_api.php')
      .replace(queryParameters: {
    'username': playlist.username,
    'password': playlist.password,
    'action': action,
    'stream_id': '$streamId',
    'limit': '24',
  });
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final request = await client.getUrl(uri);
    request.headers.set('User-Agent', 'IPTVPlayer/1.0');
    final response = await request.close().timeout(const Duration(seconds: 30));
    final body = await utf8.decoder.bind(response).join();
    final content = response.headers.contentType?.mimeType ?? '?';
    var shape = 'len=${body.length}';
    try {
      final decoded = json.decode(body);
      if (decoded is Map) {
        final listings = decoded['epg_listings'];
        shape = 'keys=${decoded.keys.take(6).join(",")} '
            'epg_listings=${listings is List ? "list(${listings.length})" : listings.runtimeType}';
      } else {
        shape = 'top=${decoded.runtimeType} len=${body.length}';
      }
    } catch (_) {
      final head = body.length > 60 ? body.substring(0, 60) : body;
      shape = 'not-json len=${body.length} head=$head';
    }
    stdout.writeln('      $action: HTTP ${response.statusCode} $content  $shape');
  } catch (error) {
    stdout.writeln('      $action: failed (${error.runtimeType})');
  } finally {
    client.close(force: true);
  }
}

Future<void> main(List<String> args) async {
  // `epg_check.dart 6` is convenient for the common case; the directory form
  // is needed only when the boxes live somewhere other than the default.
  final first = args.isNotEmpty ? args.first : null;
  final firstIsLimit = first != null && int.tryParse(first) != null;
  final dir = Directory(
    first != null && !firstIsLimit
        ? first
        : '${Platform.environment['APPDATA']}\\com.reiptv\\re_iptv\\localData',
  );
  final limit = int.tryParse(
        (firstIsLimit ? first : (args.length > 1 ? args[1] : null)) ?? '',
      ) ??
      6;

  Hive.init(dir.path);
  final settings = await Hive.openBox<dynamic>(HiveBoxes.settings);
  final raw = settings.get(StoreKeys.playlists);
  if (raw is! String) {
    stderr.writeln('No playlists stored in ${dir.path}.');
    exit(1);
  }
  const codec = SecretCodec(DpapiProtector());
  final playlists = [
    for (final e in (json.decode(raw) as List).whereType<Map>())
      (await codec.playlistFromStored(Map<String, dynamic>.from(e))).playlist,
  ];
  final activeId = settings.get(StoreKeys.recentPlaylistId)?.toString();
  final playlist = playlists.firstWhere(
    (p) => p.id == activeId,
    orElse: () => playlists.first,
  );

  final box = await Hive.openBox<dynamic>(HiveBoxes.content(playlist.id));
  final channelsRaw = box.get(ContentKeys.channels);
  final channels = (json.decode(channelsRaw as String) as List)
      .whereType<Map>()
      .map((e) => Channel.fromJson(Map<String, dynamic>.from(e)))
      .toList();

  stdout.writeln('playlist "${playlist.name}" — ${channels.length} channels');
  stdout.writeln('now ${_clock(DateTime.now().toLocal())} local '
      '(${DateTime.now().timeZoneName})');
  stdout.writeln('');

  final source = XtreamSource(playlist);
  final step = (channels.length / limit).ceil().clamp(1, channels.length);
  final sample = <Channel>[];
  for (var i = 0; i < channels.length && sample.length < limit; i += step) {
    sample.add(channels[i]);
  }

  var withGuide = 0;
  var empty = 0;
  for (final channel in sample) {
    final programs = await source.shortEpg(channel.streamId);
    final nowIndex = programs.indexWhere((p) => p.isNow);
    final unusable = programs.where((p) => !p.hasUsableTime).length;

    stdout.writeln('— ${channel.name} (id ${channel.streamId}) — '
        '${programs.length} programmes, $unusable without a time');

    if (programs.isEmpty) {
      empty++;
      stdout.writeln('   (no listings)');
      await _diagnose(playlist, channel.streamId, 'get_simple_data_table');
      await _diagnose(playlist, channel.streamId, 'get_short_epg');
      continue;
    }
    withGuide++;

    stdout.writeln('   first ${_clock(programs.first.start)} - '
        '${_clock(programs.first.end)}  ${programs.first.title}');
    if (nowIndex < 0) {
      stdout.writeln('   NOW: none marked; last ends ${_clock(programs.last.end)}');
    }
    final from = (nowIndex - 2).clamp(0, programs.length - 1);
    final to = (nowIndex + 3).clamp(0, programs.length);
    for (var i = from; i < to; i++) {
      final p = programs[i];
      stdout.writeln('   ${p.isNow ? "NOW" : "   "} '
          '${_clock(p.start)} - ${_clock(p.end)}  ${p.title}');
    }
    stdout.writeln('');
  }

  stdout.writeln('$withGuide of ${sample.length} channels returned a guide; '
      '$empty returned an empty one.');

  await box.close();
  await settings.close();
  await Hive.close();
}
