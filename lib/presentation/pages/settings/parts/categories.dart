part of '../settings_page.dart';

// ============================================================
// CATEGORIAS — cada uma é uma pasta com a sua própria página
// ============================================================

enum _SettingsCategory {
  appearance,
  nowPlaying,
  lyrics,
  sound,
  playback,
  library,
  general,
  data,
  help,
  about,
}

IconData _categoryIcon(_SettingsCategory c) => switch (c) {
  _SettingsCategory.appearance => Icons.palette_outlined,
  _SettingsCategory.nowPlaying => Icons.play_circle_outline_rounded,
  _SettingsCategory.lyrics => Icons.lyrics_outlined,
  _SettingsCategory.sound => Icons.equalizer_rounded,
  _SettingsCategory.playback => Icons.slow_motion_video_rounded,
  _SettingsCategory.library => Icons.library_music_outlined,
  _SettingsCategory.general => Icons.tune_rounded,
  _SettingsCategory.data => Icons.cloud_sync_outlined,
  _SettingsCategory.help => Icons.help_outline_rounded,
  _SettingsCategory.about => Icons.info_outline_rounded,
};

String _categoryTitle(AppLocalizations l10n, _SettingsCategory c) =>
    switch (c) {
      _SettingsCategory.appearance => l10n.settingsCatAppearance,
      _SettingsCategory.nowPlaying => l10n.settingsCatNowPlaying,
      _SettingsCategory.lyrics => l10n.settingsCatLyrics,
      _SettingsCategory.sound => l10n.settingsCatSound,
      _SettingsCategory.playback => l10n.settingsCatPlayback,
      _SettingsCategory.library => l10n.settingsCatLibrary,
      _SettingsCategory.general => l10n.settingsCatGeneral,
      _SettingsCategory.data => l10n.settingsCatData,
      _SettingsCategory.help => l10n.settingsCatHelp,
      _SettingsCategory.about => l10n.settingsCatAbout,
    };

/// O que há dentro de cada pasta, numa linha.
String _categoryDesc(AppLocalizations l10n, _SettingsCategory c) => switch (c) {
  _SettingsCategory.appearance => l10n.settingsCatAppearanceDesc,
  _SettingsCategory.nowPlaying => l10n.settingsCatNowPlayingDesc,
  _SettingsCategory.lyrics => l10n.settingsCatLyricsDesc,
  _SettingsCategory.sound => l10n.settingsCatSoundDesc,
  _SettingsCategory.playback => l10n.settingsCatPlaybackDesc,
  _SettingsCategory.library => l10n.settingsCatLibraryDesc,
  _SettingsCategory.general => l10n.settingsCatGeneralDesc,
  _SettingsCategory.data => l10n.settingsCatDataDesc,
  _SettingsCategory.help => l10n.settingsCatHelpDesc,
  _SettingsCategory.about => l10n.settingsCatAboutDesc,
};

/// Equalizador no topo da pasta Som: estado atual e botão para o abrir.
class _EqualizerCard extends StatelessWidget {
  const _EqualizerCard({
    required this.enabled,
    required this.preset,
    required this.onOpen,
  });
  final bool enabled;
  final String preset;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = AppLocalizations.of(context);

    return _SettingsGroup(
      colors: colors,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.md,
            AppSpacing.md,
            AppSpacing.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.settingsEqualizer,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    enabled ? preset : l10n.settingsEqOffShort,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: enabled ? colors.primary : colors.fadedText(0.5),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                l10n.settingsEqCardDesc,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.fadedText(0.55),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonal(
                  onPressed: onOpen,
                  child: Text(l10n.settingsEqOpen),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
