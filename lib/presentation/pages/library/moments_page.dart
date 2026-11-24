import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:constanza_player/core/theme/app_spacing.dart';
import 'package:constanza_player/core/theme/color_scheme_x.dart';
import 'package:constanza_player/core/utils/background_helper.dart';
import 'package:constanza_player/domain/entities/song.dart';
import 'package:constanza_player/l10n/gen/app_localizations.dart';
import 'package:constanza_player/presentation/pages/now_playing/now_playing_page.dart'
    show openLyricsPage;
import 'package:constanza_player/presentation/providers/library_provider.dart';
import 'package:constanza_player/presentation/providers/moments_provider.dart';
import 'package:constanza_player/presentation/providers/player_provider.dart';
import 'package:constanza_player/presentation/providers/theme_provider.dart';
import 'package:constanza_player/presentation/widgets/artwork_image.dart';
import 'package:constanza_player/presentation/widgets/background_wrapper.dart';
import 'package:constanza_player/services/lyrics_service.dart';
import 'package:constanza_player/services/share_service.dart';
import 'package:constanza_player/presentation/widgets/tutorial/tutorial.dart';

String _fmtPos(Duration d) {
  final m = d.inMinutes;
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$m:$s';
}

MomentQuote _quote(Moment m) => MomentQuote(
  text: m.text,
  title: m.title,
  artist: m.artist,
  songNumericId: m.numericSongId,
  name: m.name,
);

/// Partilha um momento (modelos de letra, com o trecho à volta) ou vários
/// (poster de coleção).
Future<void> shareMoments(
  BuildContext context,
  List<Moment> moments,
  Map<String, Song> byId,
) async {
  if (moments.isEmpty) return;
  final l10n = AppLocalizations.of(context);
  if (moments.length == 1) {
    final m = moments.first;
    final song = byId[m.songId];
    if (song != null) {
      final lines = LyricsService.load(m.songId);
      final idx = lines.indexWhere((l) => l.text.trim() == m.text);
      if (lines.isNotEmpty) {
        await ShareService.shareLyrics(
          context: context,
          song: song,
          lines: lines,
          highlightIndex: idx >= 0 ? idx : null,
        );
        return;
      }
    }
  }
  final single = moments.length == 1 && moments.first.hasName;
  await ShareService.shareMoments(
    context: context,
    moments: moments.map(_quote).toList(),
    heading: single ? moments.first.name!.trim() : l10n.momentsShareHeading,
  );
}

/// Pede um nome para o momento; null = cancelou.
Future<String?> askMomentName(BuildContext context, Moment m) {
  final l10n = AppLocalizations.of(context);
  final ctrl = TextEditingController(text: m.name ?? '');
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(l10n.momentsName),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        maxLength: 40,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: l10n.momentsNameHint),
        onSubmitted: (v) => Navigator.pop(ctx, v),
      ),
      actions: [
        if (m.hasName)
          TextButton(
            onPressed: () => Navigator.pop(ctx, ''),
            child: Text(l10n.momentsNameRemove),
          ),
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(l10n.momentsNameCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, ctrl.text),
          child: Text(l10n.momentsNameSave),
        ),
      ],
    ),
  ).whenComplete(ctrl.dispose);
}

/// Frases das letras guardadas com toque longo. Tocar abre o momento;
/// toque longo entra em seleção para partilhar/apagar vários de uma vez.
class MomentsPage extends ConsumerStatefulWidget {
  const MomentsPage({super.key});

  @override
  ConsumerState<MomentsPage> createState() => _MomentsPageState();
}

class _MomentsPageState extends ConsumerState<MomentsPage> {
  final Set<String> _selected = {};
  bool _sharing = false;

  bool get _selecting => _selected.isNotEmpty;

  void _toggle(Moment m) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!_selected.remove(m.id)) _selected.add(m.id);
    });
  }

  Future<void> _shareSelected(List<Moment> all, Map<String, Song> byId) async {
    if (_sharing) return;
    final chosen = all.where((m) => _selected.contains(m.id)).toList();
    setState(() => _sharing = true);
    try {
      await shareMoments(context, chosen, byId);
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  void _deleteSelected() {
    final l10n = AppLocalizations.of(context);
    final notifier = ref.read(momentsProvider.notifier);
    final removed = notifier.removeAll({..._selected});
    setState(_selected.clear);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l10n.momentsRemovedMany(removed.length)),
          action: SnackBarAction(
            label: l10n.momentsUndo,
            onPressed: () => notifier.restoreAll(removed),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final themeState = ref.watch(themeProvider);
    final moments = ref.watch(momentsProvider);
    final songs = ref.watch(libraryProvider.select((s) => s.songs));
    final byId = {for (final s in songs) s.id: s};
    // Momentos apagados noutro lado deixam de estar selecionados.
    _selected.removeWhere((id) => !moments.any((m) => m.id == id));

    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(_selected.clear);
      },
      child: BackgroundWrapper(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            leading: _selecting
                ? IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => setState(_selected.clear),
                  )
                : null,
            title: Text(
              _selecting
                  ? l10n.momentsSelected(_selected.length)
                  : l10n.momentsTitle,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            backgroundColor: BackgroundHelper.appBarColor(colors, themeState),
            elevation: 0,
            scrolledUnderElevation: 0,
            actions: _selecting
                ? [
                    IconButton(
                      tooltip: l10n.momentsSelectAll,
                      icon: const Icon(Icons.select_all_rounded),
                      onPressed: () => setState(
                        () => _selected.addAll(moments.map((m) => m.id)),
                      ),
                    ),
                    IconButton(
                      tooltip: l10n.momentsDeleteSelected,
                      icon: const Icon(Icons.delete_outline_rounded),
                      onPressed: _deleteSelected,
                    ),
                  ]
                : null,
          ),
          floatingActionButton: _selecting
              ? FloatingActionButton.extended(
                  onPressed: _sharing
                      ? null
                      : () => _shareSelected(moments, byId),
                  icon: _sharing
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2.4),
                        )
                      : const Icon(Icons.ios_share_rounded),
                  label: Text(l10n.momentsShareSelected),
                )
              : null,
          body: moments.isEmpty
              ? _Empty(l10n: l10n)
              : ListView(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    AppSpacing.sm,
                    AppSpacing.md,
                    140,
                  ),
                  children: [
                    if (!_selecting)
                      TutorialAnchor(
                        id: TutorialAnchors.momentsHeader,
                        child: _Header(count: moments.length, l10n: l10n),
                      ),
                    for (final (i, m) in moments.indexed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                        child: i == 0 && !_selecting
                            ? TutorialAnchor(
                                id: TutorialAnchors.momentsFirst,
                                child: _cardFor(m, i, byId, colors, l10n),
                              )
                            : _cardFor(m, i, byId, colors, l10n),
                      ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _cardFor(
    Moment m,
    int i,
    Map<String, Song> byId,
    ColorScheme colors,
    AppLocalizations l10n,
  ) {
    return _selecting
        ? _MomentCard(
            moment: m,
            song: byId[m.songId],
            selected: _selected.contains(m.id),
            selecting: true,
            onTap: () => _toggle(m),
            onLongPress: () => _toggle(m),
          )
        : Dismissible(
            key: ValueKey(m.id),
            direction: DismissDirection.endToStart,
            background: _DeleteBg(colors: colors),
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
            child: _MomentCard(
              moment: m,
              song: byId[m.songId],
              selected: false,
              selecting: false,
              onTap: () => showMomentDetail(context, m.id),
              onLongPress: () => _toggle(m),
            ),
          );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.count, required this.l10n});
  final int count;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.momentsCount(count),
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            l10n.momentsMultiHint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.fadedText(0.5),
            ),
          ),
        ],
      ),
    );
  }
}

class _DeleteBg extends StatelessWidget {
  const _DeleteBg({required this.colors});
  final ColorScheme colors;

  @override
  Widget build(BuildContext context) => Container(
    alignment: Alignment.centerRight,
    padding: const EdgeInsets.only(right: AppSpacing.lg),
    decoration: BoxDecoration(
      color: colors.error.withValues(alpha: 0.15),
      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
    ),
    child: Icon(Icons.delete_outline_rounded, color: colors.error),
  );
}

class _MomentCard extends ConsumerWidget {
  const _MomentCard({
    required this.moment,
    required this.song,
    required this.selected,
    required this.selecting,
    required this.onTap,
    required this.onLongPress,
  });
  final Moment moment;

  /// A música na biblioteca; null se já não existe no aparelho.
  final Song? song;
  final bool selected;
  final bool selecting;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final isCurrent = ref.watch(
      playerProvider.select((p) => p.currentSong?.id == moment.songId),
    );
    return Material(
      color: selected
          ? colors.primary.withValues(alpha: 0.12)
          : colors.onSurface.withValues(alpha: 0.035),
      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.md,
            AppSpacing.xs,
            AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            border: Border.all(
              width: 1.4,
              color: selected || isCurrent
                  ? colors.primary.withValues(alpha: selected ? 0.8 : 0.4)
                  : Colors.transparent,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ArtworkImage.song(
                    songId: moment.numericSongId,
                    size: 60,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (moment.hasName)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: Text(
                              moment.name!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        Text(
                          moment.text,
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style:
                              (moment.hasName
                                      ? theme.textTheme.bodyLarge
                                      : theme.textTheme.titleMedium)
                                  ?.copyWith(
                                    fontWeight: moment.hasName
                                        ? FontWeight.w400
                                        : FontWeight.w600,
                                    height: 1.3,
                                    color: moment.hasName
                                        ? colors.onSurface.withValues(
                                            alpha: 0.8,
                                          )
                                        : null,
                                  ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          [
                            moment.title,
                            moment.artist,
                            if (moment.position != null)
                              _fmtPos(moment.position!),
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurface.withValues(alpha: 0.55),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (selecting)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.sm,
                        2,
                        AppSpacing.sm,
                        0,
                      ),
                      child: Icon(
                        selected
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        color: selected
                            ? colors.primary
                            : colors.onSurface.withValues(alpha: 0.35),
                      ),
                    )
                  else
                    IconButton(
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
        ),
      ),
    );
  }
}

/// Abre o momento: trecho com as linhas à volta, nome, ouvir, abrir na
/// letra, partilhar e apagar.
Future<void> showMomentDetail(BuildContext context, String momentId) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _MomentDetailSheet(momentId: momentId),
  );
}

class _MomentDetailSheet extends ConsumerStatefulWidget {
  const _MomentDetailSheet({required this.momentId});
  final String momentId;

  @override
  ConsumerState<_MomentDetailSheet> createState() => _MomentDetailSheetState();
}

class _MomentDetailSheetState extends ConsumerState<_MomentDetailSheet> {
  bool _sharing = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final m = ref.watch(
      momentsProvider.select(
        (l) => l.where((x) => x.id == widget.momentId).firstOrNull,
      ),
    );
    if (m == null) return const SizedBox(height: 120);
    final songs = ref.watch(libraryProvider.select((s) => s.songs));
    final byId = {for (final s in songs) s.id: s};
    final song = byId[m.songId];
    final locale = Localizations.localeOf(context).toLanguageTag();
    final date = DateFormat.yMMMMd(locale).format(m.savedAt);

    // Linha anterior e seguinte, para o trecho não aparecer solto.
    final lines = LyricsService.load(
      m.songId,
    ).where((l) => !l.isEmpty).toList();
    final idx = lines.indexWhere((l) => l.text.trim() == m.text);
    final before = idx > 0 ? lines[idx - 1].text : null;
    final after = idx >= 0 && idx < lines.length - 1
        ? lines[idx + 1].text
        : null;
    final faded = theme.textTheme.titleMedium?.copyWith(
      color: colors.fadedText(0.35),
      height: 1.35,
    );

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.lg + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
            onTap: () => _rename(m),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      m.hasName ? m.name! : l10n.momentsName,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: m.hasName ? null : colors.fadedText(0.45),
                      ),
                    ),
                  ),
                  Icon(
                    Icons.edit_rounded,
                    size: 18,
                    color: colors.fadedText(0.45),
                  ),
                ],
              ),
            ),
          ),
          Text(
            [
              l10n.momentsSavedOn(date),
              if (m.position != null) l10n.momentsAt(_fmtPos(m.position!)),
            ].join(' · '),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.fadedText(0.5),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(AppSpacing.lg),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
              color: colors.onSurface.withValues(alpha: 0.04),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (before != null) Text(before, style: faded),
                if (before != null) const SizedBox(height: AppSpacing.sm),
                Text(
                  m.text,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    height: 1.25,
                    letterSpacing: -0.3,
                  ),
                ),
                if (after != null) const SizedBox(height: AppSpacing.sm),
                if (after != null) Text(after, style: faded),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              ArtworkImage.song(
                songId: m.numericSongId,
                size: 48,
                borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      m.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      m.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.fadedText(0.55),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (song == null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Text(
                l10n.momentsSongMissing,
                style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ),
          const SizedBox(height: AppSpacing.lg),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
            ),
            onPressed: song == null
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    ref
                        .read(playerProvider.notifier)
                        .playSongAt(song, m.position ?? Duration.zero);
                    Navigator.pop(context);
                  },
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text(l10n.momentsPlay),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: song == null
                      ? null
                      : () {
                          ref
                              .read(playerProvider.notifier)
                              .playSongAt(song, m.position ?? Duration.zero);
                          final nav = Navigator.of(context);
                          nav.pop();
                          openLyricsPage(nav.context, song);
                        },
                  icon: const Icon(Icons.lyrics_outlined),
                  label: Text(l10n.momentsOpenLyrics),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: _sharing
                      ? null
                      : () async {
                          setState(() => _sharing = true);
                          try {
                            await shareMoments(context, [m], byId);
                          } finally {
                            if (mounted) setState(() => _sharing = false);
                          }
                        },
                  icon: const Icon(Icons.ios_share_rounded),
                  label: Text(l10n.lyricsLineShare),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: colors.error),
            onPressed: () {
              final notifier = ref.read(momentsProvider.notifier);
              final index = ref.read(momentsProvider).indexOf(m);
              final messenger = ScaffoldMessenger.of(context);
              notifier.remove(m.id);
              Navigator.pop(context);
              messenger
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  SnackBar(
                    content: Text(l10n.momentsRemoved),
                    action: SnackBarAction(
                      label: l10n.momentsUndo,
                      onPressed: () => notifier.restore(m, index),
                    ),
                  ),
                );
            },
            icon: const Icon(Icons.delete_outline_rounded),
            label: Text(l10n.momentsDelete),
          ),
        ],
      ),
    );
  }

  Future<void> _rename(Moment m) async {
    final name = await askMomentName(context, m);
    if (name == null || !mounted) return;
    ref.read(momentsProvider.notifier).rename(m.id, name);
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
