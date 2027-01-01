import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../blocs/playlist_bloc.dart';
import '../../blocs/settings_bloc.dart';
import '../../core/di/injector.dart';
import '../../core/theme/app_theme.dart';
import '../../data/repositories/backup_repository.dart';
import '../../data/repositories/playlist_repository.dart';
import '../../data/storage/backup_codec.dart';
import '../../widgets/common.dart';
import '../../widgets/pin_dialog.dart';

/// The system's own dialogs for saving and opening a file.
class BackupFiles {
  const BackupFiles();

  static const _extension = 'reiptv';

  /// Returns whether it was saved, rather than cancelled.
  Future<bool> save(Uint8List bytes) async {
    final date = DateTime.now().toIso8601String().substring(0, 10);
    final saved = await FilePicker.saveFile(
      dialogTitle: 'Save backup',
      fileName: 're_iptv-backup-$date.$_extension',
      bytes: bytes,
      windowsOptions: const WindowsOptions(saveExtensions: [_extension]),
    );
    return saved != null;
  }

  /// The contents of the file chosen, or null when none was.
  ///
  /// Every file is offered: Android goes by file types, and does not know this one.
  Future<Uint8List?> open() async {
    final file = await FilePicker.pickFile(dialogTitle: 'Open backup');
    if (file == null) return null;
    if ((await file.length() ?? 0) > BackupCodec.maxBytes) {
      throw const BackupException('This file is not a backup of this app.');
    }
    return file.readAsBytes();
  }
}

/// Offers to make a backup or to restore one.
Future<void> showBackupDialog(
  BuildContext context, {
  BackupFiles files = const BackupFiles(),
}) async {
  final create = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Backup & restore', style: TextStyle(fontSize: 16)),
      content: SizedBox(
        width: fitWidth(context, 420, inset: 128),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Choice(
              icon: Icons.save_alt,
              title: 'Create a backup',
              detail: 'Saves your playlists, favourites and watch history to a file '
                  'protected by a password.',
              onTap: () => Navigator.of(dialogContext).pop(true),
            ),
            _Choice(
              icon: Icons.settings_backup_restore,
              title: 'Restore a backup',
              detail: 'Adds what is in a backup to this device. Nothing here is removed.',
              onTap: () => Navigator.of(dialogContext).pop(false),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Close', style: TextStyle(color: AppColors.textMuted)),
        ),
      ],
    ),
  );
  if (create == null || !context.mounted) return;
  await (create ? createBackup : restoreBackup)(context, files: files);
}

/// Asks for a password and saves a backup where the viewer chooses.
Future<void> createBackup(
  BuildContext context, {
  BackupFiles files = const BackupFiles(),
}) async {
  final messenger = ScaffoldMessenger.of(context);
  // The file holds the logins, and no lock on hidden categories goes with them.
  final pin = context.read<SettingsBloc>().state.pin;
  if (!await requestPin(context, expected: pin) || !context.mounted) return;

  final backup = getIt<BackupRepository>();
  final included = backup.included;
  final skipped = getIt<PlaylistRepository>().playlists.length - included.length;
  if (included.isEmpty) {
    _say(messenger, 'There are no playlists to back up.');
    return;
  }
  final bytes = await showDialog<Uint8List>(
    context: context,
    builder: (_) => _PasswordDialog<Uint8List>(
      title: 'Create a backup',
      message: 'Choose a password for the file. You need it to restore the backup, and '
          'it cannot be recovered if you forget it.',
      action: 'Continue',
      choosing: true,
      run: backup.create,
    ),
  );
  if (bytes == null) return;
  try {
    if (!await files.save(bytes)) return;
    _say(
      messenger,
      skipped == 0
          ? 'Backup saved.'
          : 'Backup saved without $skipped of your playlists: '
              'the login cannot be read on this device.',
    );
  } catch (_) {
    _say(messenger, 'The backup could not be saved.');
  }
}

/// Asks for a backup file and its password, and adds what is in it to this device.
Future<void> restoreBackup(
  BuildContext context, {
  BackupFiles files = const BackupFiles(),
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final playlists = context.read<PlaylistBloc>();
  // It changes which playlists there are, and the PIN guards those.
  final pin = context.read<SettingsBloc>().state.pin;
  if (!await requestPin(context, expected: pin) || !context.mounted) return;
  final Uint8List? file;
  try {
    file = await files.open();
  } on BackupException catch (error) {
    _say(messenger, error.message);
    return;
  } catch (_) {
    _say(messenger, 'The file could not be opened.');
    return;
  }
  if (file == null || !context.mounted) return;

  final done = await showDialog<({int added, int merged})>(
    context: context,
    builder: (_) => _PasswordDialog(
      title: 'Restore a backup',
      message: 'Enter the password the backup was made with.',
      action: 'Restore',
      run: (password) async {
        final result = await getIt<BackupRepository>().restore(file!, password);
        playlists.add(const PlaylistsRestored());
        return result;
      },
    ),
  );
  if (done == null) return;
  _say(
    messenger,
    'Backup restored. Playlists added: ${done.added}, already here: ${done.merged}.',
  );
}

void _say(ScaffoldMessengerState messenger, String text) =>
    messenger.showSnackBar(SnackBar(content: Text(text)));

class _Choice extends StatelessWidget {
  const _Choice({
    required this.icon,
    required this.title,
    required this.detail,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon, color: context.palette.accent),
        title: Text(title, style: const TextStyle(fontSize: 13.5, color: AppColors.textPrimary)),
        subtitle: Text(detail, style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
        onTap: onTap,
      );
}

/// Asks for a password and closes with what [run] makes of it. A failure is shown
/// in place, so that a mistyped password can be corrected.
class _PasswordDialog<T> extends StatefulWidget {
  const _PasswordDialog({
    required this.title,
    required this.message,
    required this.action,
    required this.run,
    this.choosing = false,
  });

  final String title;
  final String message;
  final String action;
  final Future<T> Function(String password) run;

  /// Whether this is a new password, which is typed twice and has a least length.
  final bool choosing;

  @override
  State<_PasswordDialog<T>> createState() => _PasswordDialogState<T>();
}

class _PasswordDialogState<T> extends State<_PasswordDialog<T>> {
  static const _minLength = 8;

  final _password = TextEditingController();
  final _repeated = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _password.dispose();
    _repeated.dispose();
    super.dispose();
  }

  String? _problem() {
    if (!widget.choosing) return _password.text.isEmpty ? 'Enter the password.' : null;
    if (_password.text.length < _minLength) return 'Use at least $_minLength characters.';
    if (_password.text != _repeated.text) return 'The two passwords are not the same.';
    return null;
  }

  Future<void> _submit() async {
    if (_busy) return;
    final problem = _problem();
    setState(() {
      _error = problem;
      _busy = problem == null;
    });
    if (problem != null) return;
    try {
      final result = await widget.run(_password.text);
      if (mounted) Navigator.of(context).pop(result);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error is BackupException ? error.message : 'Something went wrong. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return PopScope(
      // Work under way is a second or so, and its result would have nowhere to go.
      canPop: !_busy,
      child: AlertDialog(
        title: Text(widget.title, style: const TextStyle(fontSize: 16)),
        content: SizedBox(
          width: fitWidth(context, 380, inset: 128),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.message,
                  style: const TextStyle(color: AppColors.textMuted, fontSize: 11.5),
                ),
                const SizedBox(height: 12),
                _field(_password, 'Password', autofocus: true, last: !widget.choosing),
                if (widget.choosing) ...[
                  const SizedBox(height: 8),
                  _field(_repeated, 'Repeat password', last: true),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
                ],
                if (_busy) ...[
                  const SizedBox(height: 12),
                  LinearProgressIndicator(color: palette.accent),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancel', style: TextStyle(color: AppColors.textMuted)),
          ),
          ElevatedButton(
            onPressed: _busy ? null : _submit,
            style: ElevatedButton.styleFrom(
              backgroundColor: palette.accent,
              foregroundColor: inkOn(palette.accent),
              elevation: 0,
            ),
            child: Text(widget.action),
          ),
        ],
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String hint, {
    bool autofocus = false,
    required bool last,
  }) =>
      TextField(
        controller: controller,
        autofocus: autofocus,
        enabled: !_busy,
        obscureText: true,
        enableSuggestions: false,
        autocorrect: false,
        textInputAction: last ? TextInputAction.done : TextInputAction.next,
        onSubmitted: last ? (_) => _submit() : null,
        decoration: InputDecoration(hintText: hint),
      );
}
