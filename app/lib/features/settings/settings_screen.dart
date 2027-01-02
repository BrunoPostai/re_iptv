import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../blocs/playlist_bloc.dart';
import '../../blocs/settings_bloc.dart';
import '../../core/config/app_config.dart';
import '../../core/di/injector.dart';
import '../../core/i18n/l10n.dart';
import '../../core/platform/window_class.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../data/repositories/content_repository.dart';
import '../../data/repositories/playlist_repository.dart';
import '../../data/sources/playlist_source.dart';
import '../../data/storage/app_storage.dart';
import '../../widgets/common.dart';
import '../../widgets/pin_dialog.dart';
import '../../widgets/title_bar.dart';
import '../playlist/playlist_screen.dart';
import 'backup_dialog.dart';

/// Application settings, in groups: one column on a phone, two in a window.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final config = getIt<AppConfig>();
    final features = config.features;
    final settings = context.watch<SettingsBloc>().state;
    final l10n = settings.l10n;

    List<Widget> groups() {
      Widget section(String title, List<Widget> rows) =>
          _SettingsGroup(title: title, rows: rows);

      Widget row(IconData icon, String label, VoidCallback onTap, {String? value}) =>
          _SettingsRow(icon: icon, label: label, value: value, onTap: onTap);

      return [
        section('Account', [
          if (features.userAccount)
            row(Icons.account_box_outlined, l10n.t('user_account'), () => _showAccount(context)),
          row(
            Icons.playlist_play,
            l10n.t('change_playlist'),
            () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const PlaylistScreen()),
            ),
          ),
        ]),
        section('Appearance', [
          if (features.themes)
            row(Icons.palette_outlined, l10n.t('change_theme'), () => _showThemes(context),
                value: settings.theme.name),
          if (features.languages)
            row(Icons.translate, l10n.t('change_language'), () => _showLanguages(context),
                value: settings.l10n.name),
        ]),
        section('Playback', [
          if (features.streamFormat)
            row(Icons.settings_input_component, l10n.t('stream_format'),
                () => _showStreamFormat(context),
                value: _streamFormatLabel(settings.streamFormat)),
          if (features.subtitleSettings)
            row(Icons.subtitles_outlined, l10n.t('subtitle_settings'),
                () => _showSubtitleSettings(context),
                value: '${settings.subtitleSize} pt'),
          row(Icons.volume_up_outlined, l10n.t('volume'), () => _showVolume(context),
              value: '${settings.volume.round()}%'),
        ]),
        if (features.parentalControl)
          section('Security', [
            row(Icons.lock_outline, l10n.t('parental_control'), () => _showParental(context),
                value: settings.pin.isEmpty ? 'Disabled' : 'PIN set'),
          ]),
        section('Categories', [
          row(Icons.visibility_off_outlined, l10n.t('hide_live_categories'),
              () => _showHideCategories(context, ContentKind.live)),
          row(Icons.visibility_off_outlined, l10n.t('hide_movie_categories'),
              () => _showHideCategories(context, ContentKind.movie)),
          row(Icons.visibility_off_outlined, l10n.t('hide_series_categories'),
              () => _showHideCategories(context, ContentKind.series)),
        ]),
        section('This app', [
          row(Icons.save_alt, l10n.t('backup_restore'), () => showBackupDialog(context)),
          row(Icons.cleaning_services_outlined, l10n.t('clear_cache'), () => _clearCache(context)),
          row(Icons.info_outline, l10n.t('about'), () => _showAbout(context)),
        ]),
      ];
    }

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
              child: ListView(
                padding: const EdgeInsets.only(bottom: 26),
                children: [
                  ScreenHeader(heading: ScreenHeading(title: l10n.t('settings'))),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: pageInset(context)),
                    child: _columns(context, groups()),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _columns(BuildContext context, List<Widget> groups) {
    Widget column(Iterable<Widget> children) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [...children],
        );
    if (WindowClass.of(context).isCompact) return column(groups);
    final half = (groups.length / 2).ceil();
    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1060),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: column(groups.take(half))),
            const SizedBox(width: 24),
            Expanded(child: column(groups.skip(half))),
          ],
        ),
      ),
    );
  }

  static String _streamFormatLabel(String format) => switch (format) {
        'm3u8' => 'HLS (m3u8)',
        'ts' => 'MPEG-TS',
        'default' => 'Default',
        _ => format,
      };

  // ------------------------------------------------------------------ dialogs

  Future<void> _showThemes(BuildContext context) async {
    final palette = context.palette;
    final config = getIt<AppConfig>();
    final settings = context.read<SettingsBloc>();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Change theme'),
        content: SizedBox(
          width: fitWidth(context, 560, inset: 128),
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final theme in config.themes)
                GestureDetector(
                  onTap: () {
                    settings.add(ThemeChanged(theme.id));
                    Navigator.of(dialogContext).pop();
                  },
                  child: Container(
                    width: 168,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: theme.id == settings.state.theme.id
                            ? palette.accent
                            : AppColors.divider,
                        width: theme.id == settings.state.theme.id ? 1.6 : 1,
                      ),
                    ),
                    child: Column(
                      children: [
                        SizedBox(
                          height: 84,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: theme.background.isEmpty
                                ? _FlatThemeSwatch(theme: theme)
                                : Image.asset(
                                    theme.background,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) => ColoredBox(
                                      color: Color(theme.accent).withValues(alpha: 0.35),
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            SizedBox(
                              width: 20,
                              height: 20,
                              child: Image.asset(
                                theme.logoSmallFor(config.branding),
                                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                theme.name,
                                style: const TextStyle(color: AppColors.textPrimary, fontSize: 14),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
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
  }

  Future<void> _showLanguages(BuildContext context) async {
    final palette = context.palette;
    final settings = context.read<SettingsBloc>();
    final languages = await L10n.available();
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Change language'),
        content: SizedBox(
          width: fitWidth(context, 420, inset: 128),
          height: 380,
          child: ListView.builder(
            itemCount: languages.length,
            itemBuilder: (context, index) {
              final language = languages[index];
              final selected = language.code == settings.state.languageCode;
              return ListTile(
                dense: true,
                title: Text(
                  language.name,
                  style: TextStyle(
                    fontSize: 13,
                    color: selected ? palette.accent : AppColors.textPrimary,
                  ),
                ),
                trailing: selected ? Icon(Icons.check, size: 16, color: palette.accent) : null,
                onTap: () {
                  settings.add(LanguageChanged(language.code));
                  Navigator.of(dialogContext).pop();
                },
              );
            },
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
  }

  Future<void> _showStreamFormat(BuildContext context) async {
    final palette = context.palette;
    final settings = context.read<SettingsBloc>();
    const options = {
      'default': 'Default (as provided by the server)',
      'm3u8': 'HLS (m3u8) — best compatibility',
      'ts': 'MPEG-TS — lowest latency',
    };
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Stream format'),
        content: SizedBox(
          width: fitWidth(context, 420, inset: 128),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final entry in options.entries)
                ListTile(
                  dense: true,
                  leading: Icon(
                    settings.state.streamFormat == entry.key
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    size: 18,
                    color: settings.state.streamFormat == entry.key
                        ? palette.accent
                        : AppColors.textMuted,
                  ),
                  title: Text(
                    entry.value,
                    style: const TextStyle(fontSize: 14, color: AppColors.textPrimary),
                  ),
                  onTap: () => settings.add(StreamFormatChanged(entry.key)),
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
  }

  Future<void> _showSubtitleSettings(BuildContext context) async {
    final palette = context.palette;
    final settings = context.read<SettingsBloc>();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) {
          final size = settings.state.subtitleSize;
          return AlertDialog(
            title: const Text('Subtitle settings'),
            content: SizedBox(
              width: fitWidth(context, 420, inset: 128),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Subtitle size',
                    style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                  ),
                  Slider(
                    value: size.toDouble(),
                    min: 10,
                    max: 60,
                    divisions: 50,
                    label: '$size pt',
                    activeColor: palette.accent,
                    inactiveColor: Colors.white24,
                    onChanged: (value) {
                      settings.add(SubtitleSizeChanged(value.round()));
                      setState(() {});
                    },
                  ),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      'Preview subtitle text',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: size.toDouble(),
                        shadows: const [Shadow(blurRadius: 4, color: Colors.black)],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Done', style: TextStyle(color: AppColors.textMuted)),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showVolume(BuildContext context) async {
    final settings = context.read<SettingsBloc>();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) {
          final volume = settings.state.volume.clamp(0.0, 100.0).toDouble();
          return AlertDialog(
            title: const Text('Playback volume'),
            content: SizedBox(
              width: fitWidth(context, 420, inset: 128),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'The volume a stream opens at, live or on demand. Changing it '
                    'while watching is what is remembered next time.',
                    style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  _VolumeSlider(
                    label: 'Every stream, live or on demand',
                    volume: volume,
                    onChanged: (value) {
                      settings.add(VolumeChanged(value));
                      setState(() {});
                    },
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Done', style: TextStyle(color: AppColors.textMuted)),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showParental(BuildContext context) async {
    final settings = context.read<SettingsBloc>();
    if (!await requestPin(context, expected: settings.state.pin) || !context.mounted) return;
    final result = await choosePin(context, current: settings.state.pin);
    if (result != null) settings.add(PinChanged(result));
  }

  Future<void> _showHideCategories(BuildContext context, ContentKind kind) async {
    final palette = context.palette;
    final playlist = getIt<PlaylistRepository>().active;
    if (playlist == null) return;
    final pin = context.read<SettingsBloc>().state.pin;
    if (!await requestPin(context, expected: pin) || !context.mounted) return;
    final categories = await getIt<ContentRepository>().categories(playlist, kind);
    if (!context.mounted) return;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => BlocBuilder<SettingsBloc, SettingsState>(
        builder: (context, state) => AlertDialog(
          title: Text(
            'Hide ${kind == ContentKind.live ? 'live' : kind == ContentKind.movie ? 'movie' : 'series'} categories',
          ),
          content: SizedBox(
            width: fitWidth(context, 460, inset: 128),
            height: 420,
            child: categories.isEmpty
                ? const Text(
                    'No categories found. Refresh the playlist first.',
                    style: TextStyle(color: AppColors.textMuted, fontSize: 14),
                  )
                : ListView.builder(
                    itemCount: categories.length,
                    itemBuilder: (context, index) {
                      final category = categories[index];
                      final hidden = state.isHidden(category.id);
                      return CheckboxListTile(
                        dense: true,
                        value: hidden,
                        activeColor: palette.accent,
                        title: Text(
                          category.name,
                          style: const TextStyle(fontSize: 14, color: AppColors.textPrimary),
                        ),
                        onChanged: (_) => context
                            .read<SettingsBloc>()
                            .add(CategoryVisibilityToggled(kind, category.id)),
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Done', style: TextStyle(color: AppColors.textMuted)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _clearCache(BuildContext context) async {
    final playlist = getIt<PlaylistRepository>().active;
    if (playlist == null) return;
    final confirmed = await confirmDialog(
      context,
      title: 'Clear cache',
      message: 'Delete cached channels, movies and series? They will be downloaded again. '
          'Favourites, watch history and resume positions are kept.',
    );
    if (!confirmed || !context.mounted) return;
    await getIt<ContentRepository>().clearCatalogue(playlist);
    if (context.mounted) {
      context.read<PlaylistBloc>().add(const PlaylistsSynced(force: true));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cache cleared. Refreshing...')),
      );
    }
  }

  Future<void> _showAbout(BuildContext context) async {
    final palette = context.palette;
    final config = getIt<AppConfig>();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(config.branding.appName),
        content: SizedBox(
          width: fitWidth(context, 460, inset: 128),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                config.branding.disclaimer,
                style: const TextStyle(fontSize: 14, color: AppColors.textPrimary, height: 1.5),
              ),
              const SizedBox(height: 12),
              Text(
                config.branding.noSellNotice,
                style: const TextStyle(fontSize: 14, color: AppColors.textMuted),
              ),
              const SizedBox(height: 12),
              SelectableText(
                config.branding.website,
                style: TextStyle(fontSize: 14, color: palette.accent),
              ),
              const SizedBox(height: 12),
              // The `data\app.so` timestamp: the quickest way to tell whether the
              // build on disk is the one in use. Closing the window without
              // restarting keeps the old build running.
              InfoRow(label: 'Build', value: buildStamp()),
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
  }

  Future<void> _showAccount(BuildContext context) async {
    final palette = context.palette;
    final storage = getIt<AppStorage>();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('User account'),
        content: SizedBox(
          width: fitWidth(context, 420, inset: 128),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              InfoRow(label: 'Device Key', value: storage.deviceKey, color: palette.accent),
              InfoRow(label: 'Mac Address', value: storage.macAddress),
              InfoRow(label: 'Device Id', value: storage.deviceId),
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
  }
}
/// One remembered volume, as a slider with its own read-out.
class _VolumeSlider extends StatelessWidget {
  const _VolumeSlider({
    required this.label,
    required this.volume,
    required this.onChanged,
  });

  final String label;
  final double volume;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: const TextStyle(color: AppColors.textPrimary, fontSize: 14)),
        Row(
          children: [
            Expanded(
              child: Slider(
                value: volume,
                max: 100,
                divisions: 20,
                label: '${volume.round()}%',
                activeColor: palette.accent,
                inactiveColor: Colors.white24,
                onChanged: (value) => onChanged(value.roundToDouble()),
              ),
            ),
            Icon(
              volume == 0 ? Icons.volume_off : Icons.volume_up_outlined,
              size: 18,
              color: AppColors.textMuted,
            ),
            const SizedBox(width: 6),
            SizedBox(
              width: 44,
              child: Text(
                '${volume.round()}%',
                style: const TextStyle(color: AppColors.textPrimary, fontSize: 13),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
      ],
    );
  }
}

/// Settings that belong together, under their name.
class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.title, required this.rows});

  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionTitle(title),
          const SizedBox(height: 10),
          Material(
            color: context.palette.surface,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: Column(children: rows),
          ),
        ],
      ),
    );
  }
}

/// What can be set, and what it is set to.
class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.value,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final String? value;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return InkWell(
      onTap: onTap,
      hoverColor: palette.surfaceRaised,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
        child: Row(
          children: [
            Icon(icon, size: 21, color: palette.muted),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (value != null) ...[
              const SizedBox(width: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 150),
                child: Text(
                  value!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: palette.muted, fontSize: 14),
                ),
              ),
            ],
            const SizedBox(width: 6),
            Icon(Icons.chevron_right, size: 20, color: palette.muted),
          ],
        ),
      ),
    );
  }
}

/// The picker's picture of a theme that has none: its floor, and its accent.
class _FlatThemeSwatch extends StatelessWidget {
  const _FlatThemeSwatch({required this.theme});

  final ThemeSpec theme;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.from(theme);
    return ColoredBox(
      color: palette.ground,
      child: Center(
        child: Container(
          width: 56,
          height: 6,
          decoration: BoxDecoration(
            color: palette.accent,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      ),
    );
  }
}
