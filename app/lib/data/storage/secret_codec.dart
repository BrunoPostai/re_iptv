import 'dart:convert';
import 'dart:developer' show log;
import 'dart:io' show gzip;
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart' show compute;

import '../models/models.dart';
import 'secret_protector.dart';

/// Turns secrets into the text that is stored for them, and back.
///
/// Without a protector — a platform that has none wired up — everything is stored
/// as it always was.
class SecretCodec {
  const SecretCodec(this._protector);

  final SecretProtector? _protector;

  bool get canSeal => _protector != null;

  /// Marks a stored string as sealed. Nothing typed by a user starts like this: a
  /// PIN is at most six characters.
  static const _prefix = 'sealed:v1:';

  /// Holds the sealed part of a stored playlist, in place of [_secretFields].
  static const _sealedField = 'sealed';

  /// The addresses are secrets too: an M3U or guide URL usually carries the
  /// account's password in it.
  static const _secretFields = ['origin_url', 'url', 'username', 'password', 'epg_url'];

  static bool isSealed(Object? stored) => stored is String && stored.startsWith(_prefix);

  static bool isPlaylistSealed(Map<String, dynamic> stored) => isSealed(stored[_sealedField]);

  /// [text] sealed, or null when it could not be.
  ///
  /// The result has been opened again and compared, because whoever asked is
  /// about to throw the original away.
  Future<String?> seal(String text) async {
    final protector = _protector;
    if (protector == null) return null;
    try {
      final sealed = await protector.protect(utf8.encode(text));
      if (utf8.decode(await protector.unprotect(sealed)) != text) return null;
      return '$_prefix${base64.encode(sealed)}';
    } catch (error) {
      log('A secret could not be sealed (${error.runtimeType})');
      return null;
    }
  }

  /// What [seal] was given, or null when this device cannot open it.
  Future<String?> open(String stored) async {
    final protector = _protector;
    if (protector == null) return null;
    try {
      final sealed = base64.decode(stored.substring(_prefix.length));
      return utf8.decode(await protector.unprotect(sealed));
    } catch (error) {
      log('A stored secret could not be opened (${error.runtimeType})');
      return null;
    }
  }

  static const _largeKey = 'key';
  static const _largeData = 'data';

  /// [value], which has to be JSON, encrypted for storage, or null when that is not
  /// possible here.
  ///
  /// For what runs to megabytes. The system's key is slow on that much, and is used
  /// on the isolate that draws the frame, so it only seals a key made for the
  /// occasion, and the rest happens in a background isolate.
  Future<Map<String, Object>?> sealLarge(Object value) async {
    final key = Uint8List.fromList(SecretKeyData.random(length: 32).bytes);
    final sealedKey = await seal(base64.encode(key));
    if (sealedKey == null) return null;
    return {_largeKey: sealedKey, _largeData: await compute(_encryptLarge, (value, key))};
  }

  /// What [sealLarge] was given, or null when there is nothing this device can open.
  Future<Object?> openLarge(Object? stored) async {
    if (stored is! Map) return null;
    final sealedKey = stored[_largeKey];
    final data = stored[_largeData];
    if (!isSealed(sealedKey) || data is! Uint8List) return null;
    final key = await open(sealedKey as String);
    if (key == null) return null;
    try {
      return await compute(_decryptLarge, (data, base64.decode(key)));
    } catch (error) {
      log('Stored data could not be decrypted (${error.runtimeType})');
      return null;
    }
  }

  static final _cipher = AesGcm.with256bits();

  static Future<Uint8List> _encryptLarge((Object, Uint8List) input) async {
    final (value, key) = input;
    final box = await _cipher.encrypt(
      gzip.encode(utf8.encode(json.encode(value))),
      secretKey: SecretKey(key),
    );
    return box.concatenation();
  }

  static Future<Object?> _decryptLarge((Uint8List, Uint8List) input) async {
    final (data, key) = input;
    final box = SecretBox.fromConcatenation(
      data,
      nonceLength: _cipher.nonceLength,
      macLength: _cipher.macAlgorithm.macLength,
    );
    final plain = await _cipher.decrypt(box, secretKey: SecretKey(key));
    return json.decode(utf8.decode(gzip.decode(plain)));
  }

  /// The form [playlist] is stored in: sealed, or as plain as ever when the
  /// system refuses. Losing a playlist is worse than sealing it at a later start.
  Future<Map<String, dynamic>> playlistToStored(Playlist playlist) async {
    final fields = playlist.toJson();
    final sealed = await seal(json.encode({for (final key in _secretFields) key: fields[key]}));
    if (sealed == null) return fields;
    return {
      for (final e in fields.entries)
        if (!_secretFields.contains(e.key)) e.key: e.value,
      _sealedField: sealed,
    };
  }

  /// The playlist behind [stored], and whether its secrets could be read. When
  /// they could not, the playlist has its name and no login.
  Future<({Playlist playlist, bool readable})> playlistFromStored(
    Map<String, dynamic> stored,
  ) async {
    if (!isPlaylistSealed(stored)) {
      return (playlist: Playlist.fromJson(stored), readable: true);
    }
    final text = await open(stored[_sealedField] as String);
    return (
      playlist: Playlist.fromJson({
        ...stored,
        if (text != null) ...Map<String, dynamic>.from(json.decode(text) as Map),
      }),
      readable: text != null,
    );
  }
}
