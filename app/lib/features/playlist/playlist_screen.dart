import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../blocs/playlist_bloc.dart';
import '../../blocs/settings_bloc.dart';
import '../../core/config/app_config.dart';
import '../../core/di/injector.dart';
import '../../core/platform/window_class.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/models.dart';
import '../../data/repositories/content_repository.dart';
import '../../data/storage/app_storage.dart';
import '../../widgets/category_chips.dart';
import '../../widgets/common.dart';
import '../../widgets/pill_button.dart';
import '../../widgets/title_bar.dart';
import '../settings/backup_dialog.dart';

/// Playlist management: add, select, remove and inspect account details.
class PlaylistScreen extends StatelessWidget {
  const PlaylistScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final config = getIt<AppConfig>();
    final settings = context.watch<SettingsBloc>().state;
    // The account panel is as wide as a phone, so on one it stacks under the
    // list instead of taking the width the list needs.
    final compact = WindowClass.of(context).isCompact;

    return Scaffold(
      body: AppBackground(
        image: settings.theme.background,
        child: Column(
          children: [
            AppTitleBar(
              title: config.branding.windowTitle,
              logo: settings.theme.logoSmallFor(config.branding),
              onBack: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: BlocBuilder<PlaylistBloc, PlaylistState>(
                builder: (context, state) {
                  final add = PillButton(
                    label: settings.l10n.t('add_playlist'),
                    icon: Icons.add,
                    primary: true,
                    onPressed: () => _addPlaylist(context),
                  );
                  final list = [
                    if (state.playlists.isEmpty)
                      _NoPlaylists(restoreLabel: settings.l10n.t('restore_backup'))
                    else
                      for (final playlist in state.playlists)
                        _PlaylistRow(
                          playlist: playlist,
                          active: playlist.id == state.active?.id,
                          onSelect: () =>
                              context.read<PlaylistBloc>().add(PlaylistSelected(playlist.id)),
                          onRemove: () => _removePlaylist(context, playlist),
                        ),
                  ];
                  final inset = pageInset(context);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ScreenHeader(
                        heading: ScreenHeading(title: settings.l10n.t('change_playlist')),
                        controls: compact ? const [] : [add],
                      ),
                      Expanded(
                        child: compact
                            ? ListView(
                                padding: EdgeInsets.fromLTRB(inset, 12, inset, 24),
                                children: [
                                  ...list,
                                  add,
                                  const SizedBox(height: 20),
                                  _AccountPanel(state: state),
                                ],
                              )
                            : Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Expanded(
                                    child: ListView(
                                      padding: EdgeInsets.fromLTRB(inset, 18, 20, 24),
                                      children: list,
                                    ),
                                  ),
                                  SizedBox(
                                    width: 380,
                                    child: SingleChildScrollView(
                                      padding: const EdgeInsets.fromLTRB(0, 18, 20, 24),
                                      child: _AccountPanel(state: state),
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _addPlaylist(BuildContext context) async {
    final bloc = context.read<PlaylistBloc>();
    final playlist = await showDialog<Playlist>(
      context: context,
      builder: (_) => const AddPlaylistDialog(),
    );
    if (playlist != null) bloc.add(PlaylistAddedEvent(playlist));
  }

  Future<void> _removePlaylist(BuildContext context, Playlist playlist) async {
    final bloc = context.read<PlaylistBloc>();
    final confirmed = await confirmDialog(
      context,
      title: 'Remove playlist',
      message: 'Remove "${playlist.name}" and all of its cached content?',
      confirmLabel: 'Remove',
    );
    if (!confirmed) return;
    await getIt<ContentRepository>().clearPlaylistCache(playlist);
    bloc.add(PlaylistRemovedEvent(playlist.id));
  }
}

/// A new installation: nothing to choose from yet, and the place to bring the
/// playlists of another device in.
class _NoPlaylists extends StatelessWidget {
  const _NoPlaylists({required this.restoreLabel});

  final String restoreLabel;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const EmptyBlock(
          message: 'No playlists yet. Add an Xtream or M3U playlist.',
          icon: Icons.playlist_add,
        ),
        TextButton.icon(
          onPressed: () => restoreBackup(context),
          icon: const Icon(Icons.settings_backup_restore, size: 18),
          label: Text(restoreLabel),
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}

/// A playlist, edged in white while it is the one in use.
class _PlaylistRow extends StatelessWidget {
  const _PlaylistRow({
    required this.playlist,
    required this.active,
    required this.onSelect,
    required this.onRemove,
  });

  final Playlist playlist;
  final bool active;
  final VoidCallback onSelect;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final quiet = TextStyle(color: palette.muted, fontSize: 14);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        button: true,
        selected: active,
        child: Material(
          color: palette.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: active ? const BorderSide(color: Colors.white, width: 3) : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onSelect,
            hoverColor: palette.surfaceRaised,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 8, 16),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          playlist.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          playlist.displayAccount,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: quiet,
                        ),
                        Text(
                          [
                            playlist.type == PlaylistType.xc ? 'Xtream Codes' : 'M3U playlist',
                            if (active) 'in use',
                          ].join(', '),
                          style: quiet,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Remove playlist',
                    onPressed: onRemove,
                    icon: Icon(Icons.delete_outline, size: 21, color: palette.muted),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AccountPanel extends StatelessWidget {
  const _AccountPanel({required this.state});

  final PlaylistState state;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final storage = getIt<AppStorage>();
    final auth = state.auth;

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
            const SectionTitle('This device'),
            const SizedBox(height: 10),
            InfoRow(label: 'Mac Address', value: storage.macAddress),
            InfoRow(label: 'Device Key', value: storage.deviceKey, color: palette.accent),
            InfoRow(label: 'Device Id', value: storage.deviceId),
            const SizedBox(height: 24),
            const SectionTitle('Account'),
            const SizedBox(height: 10),
            if (state.active == null)
              const Text(
                'No active playlist.',
                style: TextStyle(color: AppColors.textMuted, fontSize: 14),
              )
            else ...[
              InfoRow(label: 'Playlist', value: state.active!.name),
              InfoRow(label: 'Host', value: state.active!.host),
              InfoRow(
                label: 'Expires on',
                value: auth?.expiryDateTime != null ? formatDate(auth!.expiryDateTime!) : '—',
                color: (auth?.expired ?? false) ? AppColors.red : AppColors.green,
              ),
              InfoRow(label: 'Status', value: auth?.status.isEmpty ?? true ? '—' : auth!.status),
              InfoRow(label: 'Connections', value: '${auth?.maxConnections ?? '—'}'),
              if (state.error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Last refresh failed: ${state.error}',
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: AppColors.red, fontSize: 13),
                  ),
                ),
              if (auth?.isTrial == true)
                Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text(
                    'Trial account',
                    style: TextStyle(color: palette.accentBright, fontSize: 13, fontWeight: FontWeight.bold),
                  ),
                ),
            ],
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: PillButton(
                label: state.syncing ? 'Refreshing...' : 'Refresh content',
                icon: Icons.refresh,
                onPressed: state.syncing
                    ? null
                    : () => context.read<PlaylistBloc>().add(const PlaylistsSynced(force: true)),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: PillButton(
                label: 'Clear cached content',
                icon: Icons.cleaning_services_outlined,
                onPressed: state.active == null
                    ? null
                    : () async {
                        final playlist = state.active!;
                        final ok = await confirmDialog(
                          context,
                          title: 'Clear cache',
                          message: 'Delete the cached channels, movies and series for '
                              '"${playlist.name}"? They will be downloaded again on the next refresh. '
                              'Favourites, watch history and resume positions are kept.',
                        );
                        if (!ok || !context.mounted) return;
                        await getIt<ContentRepository>().clearCatalogue(playlist);
                        if (context.mounted) {
                          context.read<PlaylistBloc>().add(const PlaylistsSynced(force: true));
                        }
                      },
              ),
            ),
            const SizedBox(height: 20),
            Text(
              getIt<AppConfig>().branding.disclaimer,
              style: const TextStyle(color: AppColors.textMuted, fontSize: 13, height: 1.4),
            ),
      ],
    );

    return Container(
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      padding: const EdgeInsets.all(20),
      child: body,
    );
  }
}

/// Dialog for adding an Xtream Codes or M3U playlist.
class AddPlaylistDialog extends StatefulWidget {
  const AddPlaylistDialog({super.key});

  @override
  State<AddPlaylistDialog> createState() => _AddPlaylistDialogState();
}

class _AddPlaylistDialogState extends State<AddPlaylistDialog> {
  final _name = TextEditingController();
  final _url = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _epg = TextEditingController();
  PlaylistType _type = PlaylistType.xc;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    _username.dispose();
    _password.dispose();
    _epg.dispose();
    super.dispose();
  }

  void _submit() {
    final url = normalisePlaylistUrl(_url.text);
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'Please enter a name.');
      return;
    }
    if (url.isEmpty) {
      setState(() => _error = 'Please enter the playlist address.');
      return;
    }
    if (_type == PlaylistType.xc &&
        (_username.text.trim().isEmpty || _password.text.trim().isEmpty)) {
      setState(() => _error = 'Xtream playlists require a username and password.');
      return;
    }
    Navigator.of(context).pop(
      Playlist(
        id: const Uuid().v4(),
        name: _name.text.trim(),
        url: url,
        username: _username.text.trim(),
        password: _password.text.trim(),
        type: _type,
        epgUrl: _epg.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return AlertDialog(
      title: const Text('Add playlist'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _TypeChip(
                      label: 'Xtream Codes',
                      selected: _type == PlaylistType.xc,
                      onTap: () => setState(() => _type = PlaylistType.xc),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _TypeChip(
                      label: 'M3U / M3U8',
                      selected: _type == PlaylistType.m3u,
                      onTap: () => setState(() => _type = PlaylistType.m3u),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _Field(controller: _name, label: 'Playlist name'),
              const SizedBox(height: 10),
              _Field(
                controller: _url,
                label: _type == PlaylistType.xc ? 'Server address (http://host:port)' : 'M3U URL',
              ),
              if (_type == PlaylistType.xc) ...[
                const SizedBox(height: 10),
                _Field(controller: _username, label: 'Username'),
                const SizedBox(height: 10),
                _Field(controller: _password, label: 'Password', obscure: true),
              ],
              const SizedBox(height: 10),
              _Field(controller: _epg, label: 'EPG URL (optional)'),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: AppColors.red, fontSize: 13),
                  ),
                ),
              const Padding(
                padding: EdgeInsets.only(top: 14),
                child: Text(
                  'Credentials are stored only on this device and are never sent anywhere else.',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel', style: TextStyle(color: AppColors.textMuted)),
        ),
        ElevatedButton(
          onPressed: _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: palette.accent,
            foregroundColor: inkOn(palette.accent),
            elevation: 0,
          ),
          child: const Text('Add playlist'),
        ),
      ],
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({required this.controller, required this.label, this.obscure = false});

  final TextEditingController controller;
  final String label;
  final bool obscure;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      style: const TextStyle(fontSize: 14),
      decoration: InputDecoration(labelText: label, labelStyle: const TextStyle(fontSize: 14)),
    );
  }
}

class _TypeChip extends StatelessWidget {
  const _TypeChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: 40, child: PillChip(label: label, selected: selected, outlined: !selected, onTap: onTap));
}
