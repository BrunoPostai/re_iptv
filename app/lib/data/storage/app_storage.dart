import 'dart:convert';
import 'dart:developer' show log;
import 'dart:io';
import 'dart:math' show Random;

import 'package:flutter/foundation.dart' show compute;
import 'package:hive/hive.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/constants.dart';
import '../../core/platform/keystore_protector.dart';
import '../models/models.dart';
import 'secret_codec.dart';
import 'secret_protector.dart';

/// Local persistence.
///
/// Layout follows the observed original structure under this project's own
/// neutral names:
///  * one settings box: `hive-re-iptv-box`
///  * one content cache box per playlist: `re-iptv-<id>`
///
/// Both live in `<support>/localData`, the same directory shape the original
/// used.
class AppStorage {
  /// Secrets are sealed by [protector], or by the system's own when none is given.
  AppStorage({SecretProtector? protector})
      : _codec = SecretCodec(protector ?? platformSecretProtector());

  final SecretCodec _codec;

  late final Box<dynamic> settings;
  final Map<String, Box<dynamic>> _contentBoxes = {};

  Future<void> init() async {
    final dir = Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}localData');
    if (!await dir.exists()) await dir.create(recursive: true);
    Hive.init(dir.path);
    settings = await Hive.openBox<dynamic>(HiveBoxes.settings);
    await _ensureDeviceIdentity();
    await _openSecrets();
  }

  Box<dynamic> contentBox(String playlistId) {
    final box = _contentBoxes[playlistId];
    if (box != null && box.isOpen) return box;
    throw StateError('Content box for "$playlistId" is not open. Call openContentBox first.');
  }

  Future<Box<dynamic>> openContentBox(String playlistId) async {
    final existing = _contentBoxes[playlistId];
    if (existing != null && existing.isOpen) return existing;
    final box = await Hive.openBox<dynamic>(HiveBoxes.content(playlistId));
    _contentBoxes[playlistId] = box;
    return box;
  }

  Future<void> closeContentBox(String playlistId) async {
    final box = _contentBoxes.remove(playlistId);
    await box?.close();
  }

  /// Clears the settings box and every content cache opened by this instance.
  Future<void> clearAll() async {
    for (final box in _contentBoxes.values) {
      if (box.isOpen) await box.clear();
    }
    _playlists = const [];
    _unreadable.clear();
    _pin = '';
    await _writeSecrets(settings.clear);
  }

  Future<void> _ensureDeviceIdentity() async {
    if (settings.get(StoreKeys.deviceId) == null) {
      final hex = List.generate(32, (_) => Random().nextInt(16).toRadixString(16)).join();
      await settings.put(StoreKeys.deviceId, 'WINDOWS-${hex.toUpperCase()}');
    }
    if (settings.get(StoreKeys.deviceKey) == null) {
      final key = (Random().nextInt(900000) + 100000).toString();
      await settings.put(StoreKeys.deviceKey, key);
    }
    if (settings.get(StoreKeys.macAddress) == null) {
      final rnd = Random();
      final mac = List.generate(6, (_) => rnd.nextInt(256).toRadixString(16).padLeft(2, '0')).join(':');
      await settings.put(StoreKeys.macAddress, mac);
    }
  }

  String get deviceId => (settings.get(StoreKeys.deviceId) ?? '').toString();
  String get deviceKey => (settings.get(StoreKeys.deviceKey) ?? '').toString();
  String get macAddress => (settings.get(StoreKeys.macAddress) ?? '').toString();

  // ------------------------------------------------- playlists and the PIN
  //
  // Both are stored sealed, and opening a seal is asynchronous while most of the
  // app reads them from synchronous code. They are opened once, by [init], and
  // served from memory after that.

  List<Playlist>? _playlists;
  String? _pin;

  /// Stored form of the playlists this device could not open, by playlist id.
  final Map<String, Map<String, dynamic>> _unreadable = {};

  /// The last write of a secret. Sealing takes a moment, and a save that started
  /// earlier must not land on top of a later one.
  Future<void> _secretWrites = Future.value();

  Future<void> _writeSecrets(Future<void> Function() write) {
    final done = _secretWrites.then((_) => write());
    _secretWrites = done.then((_) {}, onError: (_) {});
    return done;
  }

  List<Playlist> loadPlaylists() {
    final opened = _playlists;
    if (opened != null) return opened;
    try {
      return _playlists = _storedPlaylists().map(Playlist.fromJson).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> savePlaylists(List<Playlist> playlists) {
    _playlists = List.unmodifiable(playlists);
    // Kept only while the playlist is still there and still has no address: with
    // one, its login has been entered again.
    _unreadable.removeWhere((id, _) => !playlists.any((p) => p.id == id && p.url.isEmpty));
    return _writeSecrets(() => _putPlaylists(playlists));
  }

  /// Whether the login of this playlist is stored but cannot be opened here: the
  /// key stays behind when a backup is restored onto another phone, and goes with
  /// the Windows account.
  bool isUnreadable(String playlistId) => _unreadable.containsKey(playlistId);

  /// The parental PIN, or empty when there is none.
  ///
  /// Also empty when the stored one cannot be opened. A forgotten PIN is
  /// reset with the playlists' logins, and the key that is missing is theirs too, so
  /// asking for a PIN nobody can check would lock the owner out for good. Nothing is
  /// left that could be played without the provider's login either.
  String get pin => _pin ??= _storedPin();

  Future<void> savePin(String pin) {
    _pin = pin;
    return _writeSecrets(() => _putPin(pin));
  }

  List<Map<String, dynamic>> _storedPlaylists() {
    final raw = settings.get(StoreKeys.playlists);
    if (raw is! String || raw.isEmpty) return const [];
    try {
      final decoded = json.decode(raw) as List;
      return decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (_) {
      return const [];
    }
  }

  String _storedPin() {
    final stored = readSetting(StoreKeys.lockCode, '');
    return SecretCodec.isSealed(stored) ? '' : stored;
  }

  /// A playlist that could not be opened goes back exactly as it was found, in
  /// case the key returns.
  Future<void> _putPlaylists(List<Playlist> playlists) async {
    final stored = [
      for (final p in playlists) _unreadable[p.id] ?? await _codec.playlistToStored(p),
    ];
    await settings.put(StoreKeys.playlists, json.encode(stored));
  }

  Future<void> _putPin(String pin) async {
    final sealed = pin.isEmpty ? null : await _codec.seal(pin);
    await settings.put(StoreKeys.lockCode, sealed ?? pin);
  }

  /// Opens what is stored, and seals whatever is still in plain text: everything,
  /// on the first start after an update from a version that stored it that way.
  ///
  /// Nothing that goes wrong here may keep the app from starting, and nothing is
  /// written over a value that was not understood.
  Future<void> _openSecrets() async {
    final storedPin = readSetting(StoreKeys.lockCode, '');
    _pin = SecretCodec.isSealed(storedPin) ? await _codec.open(storedPin) ?? '' : storedPin;

    final stored = _storedPlaylists();
    final playlists = <Playlist>[];
    try {
      for (final entry in stored) {
        final (:playlist, :readable) = await _codec.playlistFromStored(entry);
        playlists.add(playlist);
        if (!readable) _unreadable[playlist.id] = entry;
      }
    } catch (error) {
      log('The stored playlists could not be read (${error.runtimeType})');
      _playlists = const [];
      _unreadable.clear();
      return;
    }
    _playlists = playlists;

    if (!_codec.canSeal) return;
    try {
      await _sealPlainText(stored, storedPin);
    } catch (error) {
      log('The stored secrets could not be sealed (${error.runtimeType})');
    }
  }

  Future<void> _sealPlainText(List<Map<String, dynamic>> stored, String storedPin) async {
    final plainPlaylists = !stored.every(SecretCodec.isPlaylistSealed);
    final plainPin = storedPin.isNotEmpty && !SecretCodec.isSealed(storedPin);
    if (plainPlaylists || plainPin) {
      await settings.put(StoreKeys.secretsSealed, false);
      if (plainPlaylists) await _putPlaylists(_playlists!);
      if (plainPin) await _putPin(storedPin);
    }
    if (readSetting(StoreKeys.secretsSealed, false)) return;

    final pinNow = readSetting(StoreKeys.lockCode, '');
    final allSealed = _storedPlaylists().every(SecretCodec.isPlaylistSealed) &&
        (pinNow.isEmpty || SecretCodec.isSealed(pinNow));
    if (!allSealed) return;
    // Hive appends, so the plain text just replaced is still in the file until the
    // file is rewritten. Recorded afterwards, so that a start cut short here is
    // finished by the next one.
    await settings.flush();
    await settings.compact();
    await settings.put(StoreKeys.secretsSealed, true);
  }

  String? get recentPlaylistId => settings.get(StoreKeys.recentPlaylistId) as String?;

  Future<void> setRecentPlaylistId(String id) => settings.put(StoreKeys.recentPlaylistId, id);

  // ---------------------------------------------------------------- settings

  T readSetting<T>(String key, T fallback) {
    final value = settings.get(key);
    return value is T ? value : fallback;
  }

  Future<void> writeSetting(String key, Object? value) => settings.put(key, value);

  List<String> readStringList(String key) {
    final raw = settings.get(key);
    if (raw is List) return raw.map((e) => e.toString()).toList();
    return const [];
  }

  Future<void> writeStringList(String key, List<String> value) => settings.put(key, value);

  Map<String, dynamic> _decodeMap(dynamic raw) {
    if (raw is String && raw.isNotEmpty) {
      try {
        return Map<String, dynamic>.from(json.decode(raw) as Map);
      } catch (_) {}
    }
    return const {};
  }

  Map<String, dynamic> readMap(String key) => _decodeMap(settings.get(key));

  Future<void> writeMap(String key, Map<String, dynamic> value) =>
      settings.put(key, json.encode(value));

  // ------------------------------------------------------------ content cache

  /// Decodes one stored JSON list in a background isolate.
  ///
  /// `json.decode` plus a model per entry is the heaviest thing this app does to
  /// a large catalogue — tens of thousands of strings and objects, all of it on
  /// the isolate that draws the frame — so the work is handed to [compute]. The
  /// finished list does still have to be copied back, but that is cheaper than
  /// parsing the JSON here, and an unreadable store degrades to an empty list
  /// exactly as it did before.
  Future<List<T>> _decodeList<T>(
    Box<dynamic> box,
    String key,
    List<T> Function(String raw) parse,
  ) async {
    final raw = box.get(key);
    if (raw is! String || raw.isEmpty) return const [];
    try {
      return await compute(parse, raw);
    } catch (_) {
      return const [];
    }
  }

  Future<void> _writeList(Box<dynamic> box, String key, List<dynamic> values) =>
      box.put(key, json.encode(values));

  Future<List<Channel>> channels(Box<dynamic> box) =>
      _decodeList(box, ContentKeys.channels, _parseChannels);

  Future<void> saveChannels(Box<dynamic> box, List<Channel> values) =>
      _writeList(box, ContentKeys.channels, values.map((e) => e.toJson()).toList());

  Future<List<Movie>> movies(Box<dynamic> box) =>
      _decodeList(box, ContentKeys.movies, _parseMovies);

  Future<void> saveMovies(Box<dynamic> box, List<Movie> values) =>
      _writeList(box, ContentKeys.movies, values.map((e) => e.toJson()).toList());

  Future<List<Series>> series(Box<dynamic> box) =>
      _decodeList(box, ContentKeys.series, _parseSeries);

  Future<void> saveSeries(Box<dynamic> box, List<Series> values) =>
      _writeList(box, ContentKeys.series, values.map((e) => e.toJson()).toList());

  Future<List<Category>> categories(Box<dynamic> box, ContentKindKey key) =>
      _decodeList(box, key.storeKey, _parseCategories);

  Future<void> saveCategories(Box<dynamic> box, ContentKindKey key, List<Category> values) =>
      _writeList(box, key.storeKey, values.map((e) => e.toJson()).toList());

  /// Replaces the whole catalogue in one write, so that the box holds either the
  /// old one or the new one and never a mix, and records when that was.
  ///
  /// Encoded in a background isolate for the same reason it is decoded in one: the
  /// viewer may be browsing the saved catalogue meanwhile.
  ///
  /// [addresses] is what an M3U playlist is played by. It is only ever stored
  /// encrypted: where that is not possible it is left out, and has to be downloaded
  /// again at the next launch.
  Future<void> saveCatalogue(
    Box<dynamic> box, {
    required Map<ContentKindKey, List<Category>> categories,
    required List<Channel> channels,
    required List<Movie> movies,
    required List<Series> series,
    required DateTime updatedAt,
    Map<String, dynamic>? addresses,
  }) async {
    final entries = <String, Object?>{
      for (final MapEntry(:key, :value) in categories.entries)
        key.storeKey: json.encode(value),
      ContentKeys.channels: await compute(_encodeList, channels),
      ContentKeys.movies: await compute(_encodeList, movies),
      ContentKeys.series: await compute(_encodeList, series),
      ContentKeys.updatedAt: updatedAt.toIso8601String(),
      // Null replaces those of the catalogue before, which do not fit this one.
      if (addresses != null) ContentKeys.addresses: await _codec.sealLarge(addresses),
    };
    await box.putAll(entries);
    // Hive appends, and by itself only tidies up after some sixty replaced
    // entries: about ten catalogues, all of them read whenever the box is opened.
    try {
      await box.compact();
    } catch (error) {
      log('The catalogue file could not be compacted (${error.runtimeType})');
    }
  }

  /// The addresses given to [saveCatalogue], or null when there are none that this
  /// device can open.
  Future<Map<String, dynamic>?> addresses(Box<dynamic> box) async {
    final opened = await _codec.openLarge(box.get(ContentKeys.addresses));
    return opened is Map<String, dynamic> ? opened : null;
  }

  /// One channel's stored guide listings, or empty when none were kept.
  ///
  /// Decoded on the calling isolate, unlike the catalogue: this is a few dozen
  /// listings for one channel, not tens of thousands of entries.
  List<EpgProgram> epgPrograms(Box<dynamic> box, String key) {
    final raw = box.get(key);
    if (raw is! String || raw.isEmpty) return const [];
    try {
      final decoded = json.decode(raw) as List;
      return decoded
          .whereType<Map>()
          .map((e) => EpgProgram.fromStoredJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveEpgPrograms(Box<dynamic> box, String key, List<EpgProgram> programs) =>
      _writeList(box, key, programs.map((e) => e.toStoredJson()).toList());

  /// Keys in [box] that begin with [prefix].
  ///
  /// Keys only: a caller that puts the day it stored something under into the key
  /// can tell what has gone stale without reading a single value.
  List<String> keysStartingWith(Box<dynamic> box, String prefix) =>
      box.keys.whereType<String>().where((key) => key.startsWith(prefix)).toList();

  Future<void> deleteKeys(Box<dynamic> box, Iterable<String> keys) => box.deleteAll(keys);

  // ------------------------------------------------------------ watch state

  List<String> idList(Box<dynamic> box, String key) {
    final raw = box.get(key);
    if (raw is String && raw.isNotEmpty) {
      return raw.split(',').where((e) => e.isNotEmpty).toList();
    }
    if (raw is List) return raw.map((e) => e.toString()).toList();
    return const [];
  }

  Future<void> saveIdList(Box<dynamic> box, String key, List<String> ids) =>
      box.put(key, ids.map((e) => '$e,').join());

  /// The resume positions under [key], without the live channels that versions up
  /// to 1.0.6 filed among the films. The next save drops those for good.
  List<WatchProgress> progressList(Box<dynamic> box, String key) {
    final raw = box.get(key);
    if (raw is! String || raw.isEmpty) return const [];
    try {
      final decoded = json.decode(raw) as List;
      return decoded
          .whereType<Map>()
          .map((e) => WatchProgress.fromJson(Map<String, dynamic>.from(e)))
          .where((e) => e.isResumable)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveProgressList(Box<dynamic> box, String key, List<WatchProgress> values) =>
      _writeList(box, key, values.map((e) => e.toJson()).toList());
}

/// Identifies a category store inside a content box.
enum ContentKindKey {
  live(ContentKeys.channelCategories),
  movie(ContentKeys.movieCategories),
  series(ContentKeys.seriesCategories);

  const ContentKindKey(this.storeKey);
  final String storeKey;
}

// Top-level, so [compute] can run them in a background isolate. Each parser is
// handed a raw JSON string and returns finished models.

String _encodeList(List<Object> models) => json.encode(models);

List<Channel> _parseChannels(String raw) => _parseList(raw, Channel.fromJson);

List<Movie> _parseMovies(String raw) => _parseList(raw, Movie.fromJson);

List<Series> _parseSeries(String raw) => _parseList(raw, Series.fromJson);

List<Category> _parseCategories(String raw) => _parseList(raw, Category.fromJson);

List<T> _parseList<T>(String raw, T Function(Map<String, dynamic>) fromJson) {
  final decoded = json.decode(raw) as List;
  return decoded.whereType<Map>().map((e) => fromJson(Map<String, dynamic>.from(e))).toList();
}
