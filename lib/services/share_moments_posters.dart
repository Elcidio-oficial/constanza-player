part of 'share_service.dart';

// ============================================================
// MOMENTOS — vários trechos guardados num só poster
// ============================================================

/// Dados de um momento para o poster (sem depender do provider).
@immutable
class MomentQuote {
  const MomentQuote({
    required this.text,
    required this.title,
    required this.artist,
    required this.songNumericId,
    this.name,
  });
  final String text;
  final String title;
  final String artist;
  final int songNumericId;
  final String? name;
}

/// "Coleção": até 4 trechos empilhados, cada um com a sua música.
class _MomentsListPoster extends StatelessWidget {
  const _MomentsListPoster({
    required this.moments,
    required this.extra,
    required this.heading,
    required this.palette,
    required this.artImage,
  });
  final List<MomentQuote> moments;
  final int extra;
  final String heading;
  final ArtworkPalette palette;
  final ui.Image? artImage;

  @override
  Widget build(BuildContext context) {
    final accent = _toneAccent(context, palette.vibrant);
    final ink = _ink(context);
    // Menos trechos → letra maior; o poster nunca fica meio vazio.
    final size = switch (moments.length) {
      1 => 84.0,
      2 => 64.0,
      3 => 52.0,
      _ => 44.0,
    };

    return Stack(
      fit: StackFit.expand,
      children: [
        _RecapBackground(palette: palette, artImage: artImage),
        _RecapFrame(
          monthLabel: heading,
          accent: accent,
          pill: 'MOMENTOS',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final (i, m) in moments.indexed) ...[
                if (i > 0)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 36),
                    child: Container(
                      height: 1.5,
                      color: ink.withValues(alpha: 0.10),
                    ),
                  ),
                if (m.name != null && m.name!.trim().isNotEmpty) ...[
                  _RecapLabel(m.name!.trim().toUpperCase(), color: accent),
                  const SizedBox(height: 14),
                ],
                Text(
                  '“${m.text}”',
                  maxLines: moments.length == 1 ? 8 : 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ink,
                    fontSize: size,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -size / 40,
                    height: 1.14,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  '${m.title}  ·  ${m.artist}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ink.withValues(alpha: 0.62),
                    fontSize: 28,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (extra > 0) ...[
                const SizedBox(height: 40),
                Text(
                  '+ $extra ${extra == 1 ? "momento" : "momentos"}',
                  style: TextStyle(
                    color: accent,
                    fontSize: 30,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// "Destaque": o primeiro trecho em grande, os restantes como notas.
class _MomentsFeaturePoster extends StatelessWidget {
  const _MomentsFeaturePoster({
    required this.moments,
    required this.heading,
    required this.palette,
    required this.artImage,
  });
  final List<MomentQuote> moments;
  final String heading;
  final ArtworkPalette palette;
  final ui.Image? artImage;

  @override
  Widget build(BuildContext context) {
    final accent = _toneAccent(context, palette.vibrant);
    final ink = _ink(context);
    final lead = moments.first;
    final rest = moments.skip(1).toList();
    final long = lead.text.length > 70;

    return Stack(
      fit: StackFit.expand,
      children: [
        _RecapBackground(palette: palette, artImage: artImage),
        _RecapFrame(
          monthLabel: heading,
          accent: accent,
          pill: 'MOMENTOS',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _ArtThumb(image: artImage, palette: palette, size: 120),
                  const SizedBox(width: 28),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          lead.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: ink,
                            fontSize: 38,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.8,
                          ),
                        ),
                        Text(
                          lead.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: ink.withValues(alpha: 0.65),
                            fontSize: 28,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (lead.name != null &&
                          lead.name!.trim().isNotEmpty) ...[
                        _RecapLabel(
                          lead.name!.trim().toUpperCase(),
                          color: accent,
                        ),
                        const SizedBox(height: 20),
                      ],
                      Text(
                        '“${lead.text}”',
                        maxLines: rest.isEmpty ? 8 : 6,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: ink,
                          fontSize: long ? 74 : 94,
                          fontWeight: FontWeight.w800,
                          letterSpacing: long ? -1.6 : -2.4,
                          height: 1.12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              for (final m in rest)
                Padding(
                  padding: const EdgeInsets.only(top: 22),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 6,
                        height: 44,
                        margin: const EdgeInsets.only(top: 4, right: 24),
                        decoration: BoxDecoration(
                          color: accent,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          '${m.text}  —  ${m.title}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: ink.withValues(alpha: 0.82),
                            fontSize: 32,
                            fontWeight: FontWeight.w600,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Usado pelo teste de referência dos posters.
@visibleForTesting
Map<String, Widget> debugMomentPosters({
  required ui.Image? art,
  required ArtworkPalette palette,
}) {
  const quotes = [
    MomentQuote(
      text: 'E se o mundo acabar amanhã, que acabe a dançar contigo',
      title: 'Nome da Música',
      artist: 'Artista',
      songNumericId: 1,
      name: 'O nosso casamento',
    ),
    MomentQuote(
      text: 'Volto sempre a este lugar',
      title: 'Outra Música',
      artist: 'Outra Artista',
      songNumericId: 2,
    ),
    MomentQuote(
      text: 'Ninguém canta como tu cantas',
      title: 'Terceira',
      artist: 'Banda',
      songNumericId: 3,
    ),
  ];
  return {
    'momentos_colecao': _MomentsListPoster(
      moments: quotes,
      extra: 2,
      heading: 'Os meus momentos',
      palette: palette,
      artImage: art,
    ),
    'momentos_destaque': _MomentsFeaturePoster(
      moments: quotes,
      heading: 'Os meus momentos',
      palette: palette,
      artImage: art,
    ),
  };
}
