import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:constanza_player/core/theme/app_spacing.dart';
import 'package:constanza_player/core/utils/app_page_route.dart';
import 'package:constanza_player/domain/entities/artist.dart';
import 'package:constanza_player/domain/entities/song.dart';
import 'package:constanza_player/presentation/pages/library/artist_detail_page.dart';
import 'package:constanza_player/presentation/providers/library_provider.dart';
import 'package:constanza_player/presentation/widgets/artist_links_text.dart';
import 'package:constanza_player/l10n/gen/app_localizations.dart';

class ArtistSelectorBottomSheet extends StatelessWidget {
  const ArtistSelectorBottomSheet({super.key, required this.artistsList});

  final List<dynamic> artistsList;

  /// Chamar a partir de uma folha que se vai fechar: lê tudo e guarda o
  /// navegador ANTES do pop — depois dele o context/ref da folha já não
  /// existem e a navegação falhava em silêncio ("não faz nada").
  static void popAndShowOrNavigate(
    BuildContext sheetContext,
    WidgetRef ref,
    Song song,
  ) {
    final nav = Navigator.of(sheetContext);
    final artists = ref.read(libraryProvider).artists;
    nav.pop();
    _showOrNavigate(nav.overlay!.context, artists, song);
  }

  static void showOrNavigate(BuildContext context, WidgetRef ref, Song song) {
    _showOrNavigate(context, ref.read(libraryProvider).artists, song);
  }

  static void _showOrNavigate(
    BuildContext context,
    List<dynamic> allArtists,
    Song song,
  ) {
    HapticFeedback.selectionClick();
    final names = ArtistLinksText.splitArtists(song.artist);
    // O MediaStore guarda colaborações como UM artista ("Chris Brown, Tank"):
    // os nomes separados muitas vezes não existem sozinhos na biblioteca e a
    // lista ficava vazia — o botão "não fazia nada". Sem correspondência,
    // abre um artista criado a partir do nome; a página filtra as músicas
    // por nome (incluindo colaborações), por isso mostra tudo dele.
    final found = <Artist>[
      for (final n in names)
        allArtists
                .whereType<Artist>()
                .where((a) => a.name.toLowerCase() == n.toLowerCase())
                .firstOrNull ??
            Artist(id: 'name:${n.toLowerCase()}', name: n),
    ];

    if (found.length == 1) {
      Navigator.of(
        context,
      ).push(AppPageRoute(page: ArtistDetailPage(artist: found.first)));
    } else if (found.length > 1) {
      final colors = Theme.of(context).colorScheme;

      showModalBottomSheet(
        context: context,
        backgroundColor: colors.surfaceContainer,
        // Listas longas de artistas (colaborações) + janela baixa estouravam
        // ("BOTTOM OVERFLOWED"). Com isScrollControlled + scroll abaixo, rola.
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppSpacing.radiusXl),
          ),
        ),
        builder: (_) => ArtistSelectorBottomSheet(artistsList: found),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final theme = Theme.of(context);

    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: AppSpacing.xs),
            Container(
              width: 32,
              height: 4,
              decoration: BoxDecoration(
                color: colors.outline.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              AppLocalizations.of(context).songOptionsChooseArtist,
              style: theme.textTheme.titleSmall?.copyWith(
                color: colors.onSurface.withValues(alpha: 0.7),
              ),
            ),
            Divider(color: colors.outline.withValues(alpha: 0.15)),
            for (final a in artistsList)
              ListTile(
                leading: const Icon(Icons.person_outline_rounded),
                title: Text(a.name),
                onTap: () {
                  HapticFeedback.lightImpact();
                  // Navegador guardado antes de fechar a folha.
                  final nav = Navigator.of(context);
                  nav.pop();
                  nav.push(AppPageRoute(page: ArtistDetailPage(artist: a)));
                },
              ),
            const SizedBox(height: AppSpacing.md),
          ],
        ),
      ),
    );
  }
}
