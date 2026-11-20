part of '../home_page.dart';

/// Retrospetiva do mês e Momentos no Início, como duas linhas de uma lista:
/// a capa real dá a cor, o texto diz o que lá está. Sem tintas nem rótulos.
class HomeSpotlight extends ConsumerWidget {
  const HomeSpotlight({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final moments = ref.watch(momentsProvider);
    // Recalcula quando muda a música (o tempo ouvido avança).
    ref.watch(playerProvider.select((p) => p.currentSong?.id));
    final now = DateTime.now();
    final recap = ListeningStatsService.recap(
      DateTime(now.year, now.month),
      withTopLine: false,
    );
    final top = recap?.songs.firstOrNull;
    final latest = moments.firstOrNull;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final month = DateFormat.MMMM(locale).format(now);
    final listened = recap?.totalListened ?? Duration.zero;
    final h = listened.inHours;
    final time = h > 0
        ? l10n.recapHoursMinutes(h, listened.inMinutes.remainder(60))
        : l10n.recapMinutes(listened.inMinutes);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
        AppSpacing.xs,
      ),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: colors.onSurface.withValues(alpha: 0.035),
          borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        ),
        child: Column(
          children: [
            _SpotlightRow(
              artworkId: top?.numericId,
              fallbackIcon: Icons.calendar_month_rounded,
              title: l10n.homeRecapTitle(month),
              subtitle: recap == null
                  ? l10n.homeSpotlightRecapEmpty
                  : top == null
                  ? time
                  : l10n.homeRecapSubtitle(time, top.title),
              onTap: () => context.push('/recap'),
            ),
            Divider(
              height: 1,
              indent: 88,
              color: colors.onSurface.withValues(alpha: 0.08),
            ),
            _SpotlightRow(
              artworkId: latest?.numericSongId,
              fallbackIcon: Icons.bookmark_border_rounded,
              title: latest == null
                  ? l10n.homeSpotlightMomentsEmpty
                  : (latest.hasName ? latest.name! : latest.text),
              titleMaxLines: 2,
              subtitle: latest == null
                  ? l10n.momentsMultiHint
                  : '${l10n.momentsTitle} · ${l10n.momentsCount(moments.length)}',
              onTap: () => context.push('/moments'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpotlightRow extends StatelessWidget {
  const _SpotlightRow({
    required this.artworkId,
    required this.fallbackIcon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.titleMaxLines = 1,
  });
  final int? artworkId;
  final IconData fallbackIcon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final int titleMaxLines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hasArt = artworkId != null && artworkId != 0;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm + 4),
        child: Row(
          children: [
            SizedBox.square(
              dimension: 56,
              child: hasArt
                  ? ArtworkImage.song(
                      songId: artworkId!,
                      size: 56,
                      borderRadius: BorderRadius.circular(10),
                    )
                  : DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.onSurface.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        fallbackIcon,
                        color: colors.onSurface.withValues(alpha: 0.5),
                      ),
                    ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: titleMaxLines,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurface.withValues(alpha: 0.6),
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: colors.onSurface.withValues(alpha: 0.35),
            ),
          ],
        ),
      ),
    );
  }
}
