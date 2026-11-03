import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:constanza_player/core/theme/app_spacing.dart';
import 'package:constanza_player/core/theme/color_scheme_x.dart';
import 'package:constanza_player/core/utils/background_helper.dart';
import 'package:constanza_player/domain/entities/song.dart';
import 'package:constanza_player/l10n/gen/app_localizations.dart';
import 'package:constanza_player/presentation/providers/library_provider.dart';
import 'package:constanza_player/presentation/providers/moments_provider.dart';
import 'package:constanza_player/presentation/providers/player_provider.dart';
import 'package:constanza_player/presentation/providers/theme_provider.dart';
import 'package:constanza_player/presentation/widgets/artwork_image.dart';
import 'package:constanza_player/presentation/widgets/background_wrapper.dart';
import 'package:constanza_player/services/lyrics_service.dart';
import 'package:constanza_player/services/share_service.dart';

/// Frases das letras guardadas com toque longo, cada uma com um botão para
/// a ouvir exatamente nesse ponto da música.
class MomentsPage extends ConsumerWidget {
  const MomentsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final themeState = ref.watch(themeProvider);
    final moments = ref.watch(momentsProvider);
    final songs = ref.watch(libraryProvider.select((s) => s.songs));
    final byId = {for (final s in songs) s.id: s};

    return BackgroundWrapper(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(
            l10n.momentsTitle,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          backgroundColor: BackgroundHelper.appBarColor(colors, themeState),
          elevation: 0,
          scrolledUnderElevation: 0,
        ),
        body: moments.isEmpty
            ? _Empty(l10n: l10n)
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.sm,
                  AppSpacing.md,
                  120,
                ),
                itemCount: moments.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: AppSpacing.sm),
                itemBuilder: (context, i) {
                  final m = moments[i];
                  return Dismissible(
                    key: ValueKey(m.id),
                    direction: DismissDirection.endToStart,
                    background: Container(
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.only(right: AppSpacing.lg),
                      decoration: BoxDecoration(
                        color: colors.error.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(
                          AppSpacing.radiusMd,
                        ),
                      ),
                      child: Icon(
                        Icons.delete_outline_rounded,
                        color: colors.error,
                      ),
                    ),
                    onDismissed: (_) {
                      final notifier = ref.read(momentsProvider.notifier);
                      notifier.remove(m.id);
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          SnackBar(
                            content: Text(l10n.momentsRemoved),
                            action: SnackBarAction(
                              label: l10n.momentsUndo,
                              onPressed: () => notifier.restore(m, i),
                            ),
                          ),
                        );
                    },
                    child: _MomentCard(moment: m, song: byId[m.songId]),
                  );
                },
              ),
      ),
    );
  }
}

class _MomentCard extends ConsumerWidget {
  const _MomentCard({required this.moment, required this.song});
  final Moment moment;

  /// A música na biblioteca; null se já não existe no aparelho.
  final Song? song;

  String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final isCurrent = ref.watch(
      playerProvider.select((p) => p.currentSong?.id == moment.songId),
    );
    final date = DateFormat.yMMMd(
      Localizations.localeOf(context).toLanguageTag(),
    ).format(moment.savedAt);

    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: colors.surface.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(
          color: isCurrent
              ? colors.primary.withValues(alpha: 0.5)
              : colors.outline.withValues(alpha: 0.08),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 3,
                  height: 22,
                  margin: const EdgeInsets.only(top: 3, right: AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: colors.primary,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Expanded(
                  child: Text(
                    moment.text,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      height: 1.3,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              ArtworkImage.song(
                songId: moment.numericSongId,
                size: 36,
                borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      moment.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      [
                        moment.artist,
                        if (moment.position != null) _fmt(moment.position!),
                        date,
                      ].join('  ·  '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.fadedText(0.45),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: l10n.lyricsLineShare,
                icon: const Icon(Icons.ios_share_rounded, size: 20),
                onPressed: song == null ? null : () => _share(context),
              ),
              IconButton.filledTonal(
                tooltip: l10n.momentsPlay,
                icon: const Icon(Icons.play_arrow_rounded),
                onPressed: song == null
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        ref
                            .read(playerProvider.notifier)
                            .playSongAt(
                              song!,
                              moment.position ?? Duration.zero,
                            );
                      },
              ),
            ],
          ),
          if (song == null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(
                l10n.momentsSongMissing,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.error.withValues(alpha: 0.8),
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _share(BuildContext context) {
    final lines = LyricsService.load(moment.songId);
    final idx = lines.indexWhere((l) => l.text.trim() == moment.text);
    ShareService.shareLyrics(
      context: context,
      song: song!,
      lines: lines,
      highlightIndex: idx >= 0 ? idx : null,
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.l10n});
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.bookmarks_outlined,
              size: 64,
              color: colors.onSurface.withValues(alpha: 0.2),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              l10n.momentsEmptyTitle,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              l10n.momentsEmptyBody,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.fadedText(0.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
