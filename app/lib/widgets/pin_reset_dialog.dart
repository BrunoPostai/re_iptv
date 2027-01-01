import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../blocs/settings_bloc.dart';
import '../core/di/injector.dart';
import '../core/theme/app_theme.dart';
import '../core/utils/formatters.dart';
import '../data/models/models.dart';
import '../data/repositories/playlist_repository.dart';
import 'common.dart';
import 'pin_dialog.dart';

/// What proves that someone set [playlist] up, or null when nothing does.
///
/// An Xtream playlist has a password. An M3U one has only its address, and that is
/// no secret when it is just the host, which the playlist screen shows.
String? _secretOf(Playlist playlist) {
  final secret = switch (playlist.type) {
    PlaylistType.xc => playlist.password,
    _ => playlist.url == playlist.host ? '' : playlist.url,
  };
  return secret.isEmpty ? null : secret;
}

/// Replaces a PIN nobody remembers, for someone who knows the login of every
/// playlist in the app. The old PIN stays until a new one is saved.
///
/// Every playlist rather than any: adding one takes no PIN, so a child could add a
/// made-up playlist and then prove to know that one. Removing the real ones to get
/// past this also removes what the PIN was protecting.
Future<void> resetForgottenPin(BuildContext context) async {
  final settings = context.read<SettingsBloc>();
  // One without an address could not be opened on this device. It plays nothing,
  // and there is no login to compare with.
  final playlists =
      getIt<PlaylistRepository>().playlists.where((p) => p.url.isNotEmpty).toList();

  final proven = await showDialog<bool>(
    context: context,
    builder: (_) => _LoginCheckDialog(playlists: playlists),
  );
  if (proven != true || !context.mounted) return;

  final pin = await choosePin(context);
  if (pin != null) settings.add(PinChanged(pin));
}

class _LoginCheckDialog extends StatefulWidget {
  const _LoginCheckDialog({required this.playlists});

  final List<Playlist> playlists;

  @override
  State<_LoginCheckDialog> createState() => _LoginCheckDialogState();
}

class _LoginCheckDialogState extends State<_LoginCheckDialog> {
  late final _answers = [for (final _ in widget.playlists) TextEditingController()];
  bool _wrong = false;

  @override
  void dispose() {
    for (final answer in _answers) {
      answer.dispose();
    }
    super.dispose();
  }

  bool _matches(Playlist playlist, String answer) {
    final typed =
        playlist.type == PlaylistType.xc ? answer.trim() : normalisePlaylistUrl(answer);
    return typed == _secretOf(playlist);
  }

  void _submit() {
    for (final (index, playlist) in widget.playlists.indexed) {
      if (!_matches(playlist, _answers[index].text)) {
        setState(() => _wrong = true);
        return;
      }
    }
    Navigator.of(context).pop(true);
  }

  /// Why the PIN cannot be reset at the moment, or null when it can.
  String? get _obstacle {
    if (widget.playlists.isEmpty) {
      return 'The PIN is reset with the login of your playlists, and there is none '
          'here. Add your playlist first.';
    }
    for (final playlist in widget.playlists) {
      if (_secretOf(playlist) == null) {
        return '"${playlist.name}" has no login to check. Remove that playlist first; '
            'you can add it again afterwards.';
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final obstacle = _obstacle;
    return AlertDialog(
      scrollable: true,
      title: const Text('Forgot PIN', style: TextStyle(fontSize: 16)),
      content: SizedBox(
        width: fitWidth(context, 380, inset: 128),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              obstacle ??
                  'Enter the login of every playlist in the app to choose a new PIN. '
                      'Your playlists, favourites and history are kept.',
              style: const TextStyle(color: AppColors.textMuted, fontSize: 11.5),
            ),
            if (obstacle == null)
              for (final (index, playlist) in widget.playlists.indexed) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _answers[index],
                  autofocus: index == 0,
                  obscureText: playlist.type == PlaylistType.xc,
                  // The keyboard must not learn the address and suggest it later.
                  autocorrect: false,
                  enableSuggestions: false,
                  keyboardType: playlist.type == PlaylistType.xc ? null : TextInputType.url,
                  style: const TextStyle(fontSize: 12.5),
                  decoration: InputDecoration(
                    labelText: playlist.type == PlaylistType.xc
                        ? 'Password of "${playlist.name}"'
                        : 'Full address of "${playlist.name}"',
                    labelStyle: const TextStyle(fontSize: 12),
                  ),
                  onSubmitted: (_) => _submit(),
                ),
              ],
            if (_wrong)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text(
                  'That does not match what is saved.',
                  style: TextStyle(color: AppColors.red, fontSize: 12),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(
            obstacle == null ? 'Cancel' : 'Close',
            style: const TextStyle(color: AppColors.textMuted),
          ),
        ),
        if (obstacle == null)
          ElevatedButton(
            onPressed: _submit,
            style: ElevatedButton.styleFrom(
              backgroundColor: palette.accent,
              foregroundColor: inkOn(palette.accent),
              elevation: 0,
            ),
            child: const Text('Continue'),
          ),
      ],
    );
  }
}
