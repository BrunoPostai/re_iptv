import 'dart:convert';
import 'dart:developer' show log;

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
