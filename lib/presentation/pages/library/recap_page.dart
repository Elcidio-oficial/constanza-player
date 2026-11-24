import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:constanza_player/core/theme/app_spacing.dart';
import 'package:constanza_player/core/theme/color_scheme_x.dart';
import 'package:constanza_player/core/utils/background_helper.dart';
import 'package:constanza_player/l10n/gen/app_localizations.dart';
import 'package:constanza_player/presentation/providers/library_provider.dart';
import 'package:constanza_player/presentation/providers/player_provider.dart';
import 'package:constanza_player/presentation/providers/theme_provider.dart';
import 'package:constanza_player/presentation/widgets/artwork_image.dart';
import 'package:constanza_player/presentation/widgets/background_wrapper.dart';
import 'package:constanza_player/services/listening_stats_service.dart';
import 'package:constanza_player/services/lyrics_service.dart';
import 'package:constanza_player/presentation/widgets/tutorial/tutorial.dart';
import 'package:constanza_player/services/share_service.dart';

/// Retrospetiva do mês: tempo de escuta, músicas e artistas mais ouvidos e a
/// frase das letras que mais se repetiu. Tudo calculado no aparelho.
class RecapPage extends ConsumerStatefulWidget {
  const RecapPage({super.key});

  @override
  ConsumerState<RecapPage> createState() => _RecapPageState();
}

class _RecapPageState extends ConsumerState<RecapPage> {
  late final List<DateTime> _months = ListeningStatsService.availableMonths();
  late DateTime? _month = _months.firstOrNull;
  MonthRecap? _recap;
  MonthRecap? _previous;
  bool _sharing = false;

  @override
  void initState() {
    super.initState();
    if (_month != null) _load(_month!);
  }

  void _load(DateTime m) {
    _recap = ListeningStatsService.recap(m);
    _previous = ListeningStatsService.recap(
      DateTime(m.year, m.month - 1),
      withTopLine: false,
    );
  }

  void _select(DateTime m) {
    setState(() {
      _month = m;
      _load(m);
    });
  }

  String _monthLabel(DateTime m) {
    final s = DateFormat.yMMMM(
      Localizations.localeOf(context).toLanguageTag(),
    ).format(m);
    return s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
  }

  Future<void> _share() async {
    final recap = _recap;
    if (recap == null || _sharing) return;
    setState(() => _sharing = true);
    try {
      await ShareService.shareRecap(
        context: context,
        recap: recap,
        monthLabel: _monthLabel(recap.month),
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final themeState = ref.watch(themeProvider);
    final recap = _recap;

    return BackgroundWrapper(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(
            l10n.recapTitle,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          backgroundColor: BackgroundHelper.appBarColor(colors, themeState),
          elevation: 0,
          scrolledUnderElevation: 0,
          actions: [
            if (recap != null)
              TutorialAnchor(
                id: TutorialAnchors.recapShare,
                child: IconButton(
                  tooltip: l10n.recapShare,
                  onPressed: _sharing ? null : _share,
                  icon: const Icon(Icons.ios_share_rounded),
                ),
              ),
          ],
        ),
        body: recap == null
            ? _Empty(l10n: l10n)
            : ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.sm,
                  AppSpacing.md,
                  120,
                ),
                children: [
                  if (_months.length > 1) ...[
                    SizedBox(
                      height: 40,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _months.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(width: AppSpacing.xs),
                        itemBuilder: (_, i) => ChoiceChip(
                          label: Text(_monthLabel(_months[i])),
                          selected: _months[i] == _month,
                          onSelected: (_) => _select(_months[i]),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  TutorialAnchor(
                    id: TutorialAnchors.recapHero,
                    child: _Hero(
                      recap: recap,
                      previous: _previous,
                      label: _monthLabel(recap.month),
                    ),
                  ),
                  if (recap.topLine != null) ...[
                    const SizedBox(height: AppSpacing.lg),
                    _SectionTitle(l10n.recapTopLine),
                    const SizedBox(height: AppSpacing.sm),
                    _LineCard(line: recap.topLine!),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  _SectionTitle(l10n.recapTopSongs),
                  const SizedBox(height: AppSpacing.xs),
                  for (final (i, s) in recap.songs.take(5).indexed)
                    _SongRow(rank: i + 1, song: s),
                  if (recap.artists.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.lg),
                    _SectionTitle(l10n.recapTopArtists),
                    const SizedBox(height: AppSpacing.xs),
                    for (final (i, a) in recap.artists.take(5).indexed)
                      _ArtistRow(rank: i + 1, artist: a),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  FilledButton.icon(
                    onPressed: _sharing ? null : _share,
                    icon: _sharing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.ios_share_rounded),
                    label: Text(l10n.recapShare),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

String _fmtListened(BuildContext context, Duration d) {
  final l10n = AppLocalizations.of(context);
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  return h > 0 ? l10n.recapHoursMinutes(h, m) : l10n.recapMinutes(m);
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.recap,
    required this.previous,
    required this.label,
  });
  final MonthRecap recap;
  final MonthRecap? previous;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final top = recap.songs.firstOrNull;

    // Variação do tempo ouvido face ao mês anterior.
    final prevMs = previous?.totalListened.inMilliseconds ?? 0;
    final delta = prevMs > 0
        ? (((recap.totalListened.inMilliseconds - prevMs) / prevMs) * 100)
              .round()
        : null;
    final prevArtists = {...?previous?.artists.map((a) => a.name)};
    final newArtists = previous == null
        ? 0
        : recap.artists.where((a) => !prevArtists.contains(a.name)).length;

    final facts = [
      if (delta != null)
        delta == 0
            ? l10n.recapVsLastMonth(0)
            : delta > 0
            ? l10n.recapMoreThanLast(delta)
            : l10n.recapLessThanLast(-delta),
      if (newArtists > 0) l10n.recapNewArtists(newArtists),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (top != null)
          ArtworkImage.song(
            songId: top.numericId,
            size: 128,
            borderRadius: BorderRadius.circular(14),
          ),
        const SizedBox(height: AppSpacing.md),
        Text(
          label,
          style: theme.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
            height: 1.1,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          l10n.recapSentence(
            _fmtListened(context, recap.totalListened),
            recap.totalPlays,
            recap.songs.length,
          ),
          style: theme.textTheme.bodyLarge?.copyWith(
            height: 1.45,
            color: colors.onSurface.withValues(alpha: 0.8),
          ),
        ),
        if (facts.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            facts.join(' · '),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurface.withValues(alpha: 0.6),
            ),
          ),
        ],
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Text(
        text,
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _Rank extends StatelessWidget {
  const _Rank(this.rank);
  final int rank;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SizedBox(
      width: 28,
      child: Text(
        '$rank',
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w900,
          color: rank == 1 ? colors.primary : colors.fadedText(0.35),
        ),
      ),
    );
  }
}

class _SongRow extends ConsumerWidget {
  const _SongRow({required this.rank, required this.song});
  final int rank;
  final RecapSong song;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Rank(rank),
          ArtworkImage.song(
            songId: song.numericId,
            size: 44,
            borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
          ),
        ],
      ),
      title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        song.artist,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall?.copyWith(
          color: colors.fadedText(0.5),
        ),
      ),
      trailing: Text(
        l10n.recapPlays(song.plays),
        style: theme.textTheme.labelLarge?.copyWith(
          color: colors.primary,
          fontWeight: FontWeight.w700,
        ),
      ),
      onTap: () {
        final lib = ref.read(libraryProvider).songs;
        final s = lib.where((x) => x.id == song.id).firstOrNull;
        if (s != null) ref.read(playerProvider.notifier).playSong(s);
      },
    );
  }
}

class _ArtistRow extends StatelessWidget {
  const _ArtistRow({required this.rank, required this.artist});
  final int rank;
  final RecapArtist artist;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Rank(rank),
          ArtworkImage.song(
            songId: artist.topSongNumericId,
            size: 44,
            isCircle: true,
          ),
        ],
      ),
      title: Text(artist.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Text(
        _fmtListened(context, artist.listened),
        style: theme.textTheme.labelLarge?.copyWith(
          color: colors.fadedText(0.6),
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _LineCard extends ConsumerWidget {
  const _LineCard({required this.line});
  final RecapLine line;

  /// Toca a música no ponto onde a frase começa (se a letra tem tempos).
  void _play(WidgetRef ref) {
    final lib = ref.read(libraryProvider).songs;
    final song = lib.where((x) => x.id == line.song.id).firstOrNull;
    if (song == null) return;
    final at = LyricsService.load(
      song.id,
    ).where((l) => l.text.trim() == line.text).firstOrNull?.timestamp;
    ref.read(playerProvider.notifier).playSongAt(song, at ?? Duration.zero);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      onTap: () => _play(ref),
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: colors.surface.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          border: Border.all(color: colors.outline.withValues(alpha: 0.08)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '“${line.text}”',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
                height: 1.25,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              '${line.song.title} · ${line.song.artist}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.fadedText(0.55),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.recapLineTimes(line.times),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Icon(
                  Icons.play_circle_fill_rounded,
                  color: colors.primary,
                  semanticLabel: l10n.recapPlayLine,
                ),
              ],
            ),
          ],
        ),
      ),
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
              Icons.auto_awesome_rounded,
              size: 64,
              color: colors.onSurface.withValues(alpha: 0.2),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              l10n.recapEmptyTitle,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              l10n.recapEmptyBody,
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
