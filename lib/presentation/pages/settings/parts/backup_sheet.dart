part of '../settings_page.dart';

// ============================================================
// BACKUP SHEET — backup completo ou só das letras, via ficheiro JSON
// ============================================================

class _BackupSheet extends ConsumerStatefulWidget {
  const _BackupSheet();

  @override
  ConsumerState<_BackupSheet> createState() => _BackupSheetState();
}

class _BackupSheetState extends ConsumerState<_BackupSheet> {
  bool _busy = false;

  void _snack(String text, {int seconds = 3}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        duration: Duration(seconds: seconds),
      ),
    );
  }

  Future<void> _export({required bool lyricsOnly}) async {
    setState(() => _busy = true);
    final songs = ref.read(libraryProvider).songs;
    final ok = lyricsOnly
        ? await BackupService.exportLyricsAndShare(songs)
        : await BackupService.exportAndShare(songs);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) _snack(AppLocalizations.of(context).backupExportFailed);
  }

  Future<void> _import() async {
    final l10n = AppLocalizations.of(context);
    setState(() => _busy = true);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['json'],
        withData: true,
      );
      if (!mounted || result == null || result.files.isEmpty) return;
      final picked = result.files.first;

      String? content;
      final bytes = picked.bytes;
      if (bytes != null && bytes.isNotEmpty) {
        content = utf8.decode(bytes, allowMalformed: true);
      } else if (picked.path != null) {
        content = await File(picked.path!).readAsString();
      }
      if (!mounted) return;
      if (content == null || content.isEmpty) {
        _snack(l10n.backupFileEmptyOrUnreadable);
        return;
      }

      final restored = await BackupService.importFromString(
        content,
        ref.read(libraryProvider).songs,
      );
      if (!mounted) return;
      if (restored == null) {
        _snack(l10n.backupInvalidFormat);
        return;
      }

      // Aplicar já — sem reiniciar o app.
      if (restored.settings > 0) {
        await ref.read(themeProvider.notifier).reloadFromStorage();
        ref.read(audioSettingsProvider.notifier).reloadFromStorage();
        ref.read(playlistProvider.notifier).loadFromStorage();
        ref.read(momentsProvider.notifier).reload();
        ref.read(controlStyleProvider.notifier).reload();
        unawaited(ref.read(libraryProvider.notifier).reloadFromBackup());
      }

      if (!mounted) return;
      Navigator.of(context).pop();
      _snack(
        [
          l10n.backupRestoredSummary(restored.settings, restored.lyrics),
          if (restored.translations > 0)
            l10n.backupTranslationsRestored(restored.translations),
          if (restored.lyricsUnmatched > 0)
            l10n.backupLyricsUnmatched(restored.lyricsUnmatched),
        ].join('\n'),
        seconds: 5,
      );
    } catch (e) {
      if (!mounted) return;
      _snack(AppLocalizations.of(context).backupFileOpenError(e.toString()));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final lyricsCount = BackupService.lyricsCount();

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.sm,
          AppSpacing.md,
          AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 32,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.outline.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              l10n.backupTitle,
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.md),
            _BackupBlock(
              icon: Icons.inventory_2_rounded,
              title: l10n.backupFullTitle,
              body: l10n.backupFullDesc,
              children: [
                FilledButton.icon(
                  onPressed: _busy ? null : () => _export(lyricsOnly: false),
                  icon: const Icon(Icons.upload_rounded, size: 18),
                  label: Text(l10n.backupExport),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            _BackupBlock(
              icon: Icons.lyrics_rounded,
              title: l10n.backupLyricsTitle,
              body: l10n.backupLyricsDesc(lyricsCount),
              children: [
                FilledButton.tonalIcon(
                  onPressed: _busy || lyricsCount == 0
                      ? null
                      : () => _export(lyricsOnly: true),
                  icon: const Icon(Icons.upload_rounded, size: 18),
                  label: Text(l10n.backupLyricsExport),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            OutlinedButton.icon(
              onPressed: _busy ? null : _import,
              icon: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.folder_open_rounded, size: 18),
              label: Text(l10n.backupImportFile),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              '${l10n.backupLyricsMatchNote}\n${l10n.backupNote}',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.fadedText(0.4),
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _BackupBlock extends StatelessWidget {
  const _BackupBlock({
    required this.icon,
    required this.title,
    required this.body,
    required this.children,
  });
  final IconData icon;
  final String title;
  final String body;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: colors.primary),
              const SizedBox(width: AppSpacing.sm),
              Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            body,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.fadedText(0.6),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          ...children,
        ],
      ),
    );
  }
}
