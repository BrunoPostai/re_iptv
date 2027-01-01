import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import '../models/models.dart';
import '../storage/backup_codec.dart';
import 'content_repository.dart';
import 'playlist_repository.dart';

/// Moves playlists, favourites and history from one device to another in a file.
///
/// The parental PIN and the settings stay behind: they belong to the device.
class BackupRepository {
  BackupRepository(this._playlists, this._content, [this._codec = const BackupCodec()]);

  final PlaylistRepository _playlists;
  final ContentRepository _content;
  final BackupCodec _codec;

  /// The playlists a backup made now would carry. One whose login cannot be read
  /// here is left out: the other device could do nothing with it.
  List<Playlist> get included => _playlists.playlists.where(_playlists.hasLogin).toList();

  Future<Uint8List> create(String password) async => _codec.encode({
        'active': _playlists.active?.id,
        'playlists': [
          for (final playlist in included)
            {'playlist': playlist.toJson(), 'state': await _content.viewerState(playlist)},
        ],
      }, password);

  /// Adds what is in [file] to what is on this device, and removes nothing.
  ///
  /// A playlist that is already here keeps its login, and gains the favourites and
  /// history. Throws a [BackupException], with nothing changed, when the file cannot
  /// be read.
  Future<({int added, int merged})> restore(Uint8List file, String password) async {
    final content = await _codec.decode(file, password);
    final List<({Playlist playlist, Map<String, dynamic> state})> entries;
    try {
      entries = [
        for (final entry in (content['playlists'] as List).cast<Map>())
          (
            playlist: Playlist.fromJson(Map<String, dynamic>.from(entry['playlist'] as Map)),
            state: Map<String, dynamic>.from(entry['state'] as Map),
          ),
      ];
    } catch (_) {
      throw const BackupException('This backup is damaged and cannot be restored.');
    }

    final here = _playlists.playlists;
    final matches = _match([for (final e in entries) e.playlist], here);
    final result = here.toList();
    final restored = <Playlist>[];
    for (final (i, entry) in entries.indexed) {
      final match = matches[i];
      final Playlist playlist;
      if (match == null) {
        playlist = _withUsableId(entry.playlist, result);
        result.add(playlist);
      } else if (_playlists.hasLogin(match)) {
        playlist = match;
      } else {
        playlist = _withId(entry.playlist, match.id);
        result[result.indexOf(match)] = playlist;
      }
      restored.add(playlist);
    }

    // The list goes first: with it in place, trying again after a failure below
    // finds every playlist and only completes its favourites and history.
    await _playlists.replaceAll(result);
    for (final (i, playlist) in restored.indexed) {
      await _content.mergeViewerState(playlist, entries[i].state);
    }
    if (here.isEmpty && restored.isNotEmpty) {
      final active = entries.indexWhere((e) => e.playlist.id == content['active']);
      await _playlists.setActive(restored[active < 0 ? 0 : active].id);
    }
    final merged = matches.nonNulls.length;
    return (added: entries.length - merged, merged: merged);
  }

  /// The playlist on this device each of [incoming] is, or null for a new one.
  ///
  /// Added by hand on two devices, the same account has two ids, so the account is
  /// compared as well. No playlist here is matched twice.
  static List<Playlist?> _match(List<Playlist> incoming, List<Playlist> here) {
    final free = here.toList();
    Playlist? take(bool Function(Playlist) test) {
      final i = free.indexWhere(test);
      return i < 0 ? null : free.removeAt(i);
    }

    final matches = [for (final p in incoming) take((h) => h.id == p.id)];
    for (final (i, p) in incoming.indexed) {
      matches[i] ??= take((h) => _account(h) == _account(p));
    }
    return matches;
  }

  static (PlaylistType, String, String) _account(Playlist p) => p.type == PlaylistType.xc
      ? (p.type, p.host.toLowerCase(), p.username)
      : (p.type, p.url.trim(), '');

  /// The id names a file on disk, so one that could be anything but a plain name is
  /// not taken from the backup.
  static Playlist _withUsableId(Playlist playlist, List<Playlist> taken) {
    final usable = RegExp(r'^[A-Za-z0-9-]{1,64}$').hasMatch(playlist.id) &&
        !taken.any((p) => p.id == playlist.id);
    return usable ? playlist : _withId(playlist, const Uuid().v4());
  }

  static Playlist _withId(Playlist playlist, String id) =>
      Playlist.fromJson({...playlist.toJson(), 'id': id});
}
