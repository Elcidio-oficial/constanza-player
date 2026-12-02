import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:on_audio_query/on_audio_query.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:constanza_player/domain/entities/album.dart';
import 'package:constanza_player/domain/entities/artist.dart';
import 'package:constanza_player/domain/entities/playlist.dart';
import 'package:constanza_player/domain/entities/song.dart';
import 'package:constanza_player/domain/entities/lyric_line.dart';
import 'package:constanza_player/l10n/gen/app_localizations.dart';
import 'package:constanza_player/services/lyrics_translation_service.dart';
import 'package:constanza_player/presentation/providers/artwork_provider.dart';
import 'package:constanza_player/services/listening_stats_service.dart';
import 'package:constanza_player/services/media_tag_service.dart';

part 'share_moments_posters.dart';

/// Separa, dentro de um verso, o original da tradução (modo "as duas").
const _trMark = '\n​';

/// Verso com a tradução (se houver) por baixo, noutra cor e mais pequena —
/// para se distinguir logo do original.
TextSpan _lyricSpan(String text, TextStyle base, Color trColor) {
  final i = text.indexOf(_trMark);
  if (i < 0) return TextSpan(text: text, style: base);
  final size = base.fontSize ?? 40;
  return TextSpan(
    style: base,
    children: [
      TextSpan(text: text.substring(0, i)),
      TextSpan(
        text: '\n${text.substring(i + _trMark.length)}',
        style: TextStyle(
          color: trColor.withValues(alpha: base.color?.a ?? 1),
          fontSize: size * 0.7,
          fontWeight: FontWeight.w600,
          fontStyle: FontStyle.italic,
          letterSpacing: 0,
          height: 1.3,
        ),
      ),
    ],
  );
}

/// Tipo do conteúdo partilhado — controla o chip e o layout.
enum _PosterKind { song, album, artist, playlist, lyrics }

/// Serviço de partilha — gera posters editoriais 1080×1920 e abre
/// o sheet nativo de compartilhamento do Android.
class ShareService {
  ShareService._();

  // Canvas no formato 9:16 (Stories / Reels / Status / Snap).
  static const double _w = 1080;
  static const double _h = 1920;

  /// Largura do PNG exportado (2K): 1440×2560.
  static const int _ultraW = 1440;

  /// Escala de captura: 1 — o poster já é montado em 1080×1920 lógicos.
  static const double _exportScale = 1;

  /// O mesmo caminho de exportação da app, para o teste dos posters.
  @visibleForTesting
  static double get debugExportScale => _exportScale;
  @visibleForTesting
  static Future<ui.Image> debugDownscale(ui.Image src) => _downscale(src);

  /// Reduz a captura para 1080×1920 com filtro de alta qualidade.
  static Future<ui.Image> _downscale(ui.Image src) {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
      src,
      Rect.fromLTWH(0, 0, src.width.toDouble(), src.height.toDouble()),
      const Rect.fromLTWH(0, 0, _w, _h),
      Paint()
        ..filterQuality = FilterQuality.high
        ..isAntiAlias = true,
    );
    final picture = recorder.endRecording();
    return picture
        .toImage(_w.toInt(), _h.toInt())
        .whenComplete(picture.dispose);
  }

  // ── API pública ─────────────────────────────────────────────

  static Future<void> shareSongs({
    required BuildContext context,
    required List<Song> songs,
    ArtworkPalette? palette,
  }) async {
    if (songs.isEmpty) return;
    final song = songs.first;
    final isSingle = songs.length == 1;
    final art = await _loadArt(song.numericId);
    final pal = await _paletteFor(art, song.numericId, palette);
    if (!context.mounted) return;

    await _renderAndShare(
      context: context,
      kind: _PosterKind.song,
      title: isSingle ? song.title : '${songs.length} músicas',
      subtitle: isSingle
          ? song.artist
          : songs.map((s) => s.artist).toSet().take(3).join(' · '),
      meta: isSingle
          ? (song.album.isNotEmpty
                ? '${song.album}  ·  ${song.durationFormatted}'
                : song.durationFormatted)
          : null,
      art: art,
      palette: pal,
      shareText: isSingle
          ? '🎵 ${song.title} — ${song.artist}'
          : '🎵 ${songs.length} músicas via Constanza',
    );
  }

  static Future<void> shareAlbum({
    required BuildContext context,
    required Album album,
    required List<Song> songs,
    ArtworkPalette? palette,
  }) async {
    final artId = album.numericId != 0
        ? album.numericId
        : (songs.isNotEmpty ? songs.first.numericId : 0);
    // Capa original embebida na 1.ª faixa (a mais nítida); depois a do
    // álbum no MediaStore; por fim a miniatura da faixa.
    final art =
        (songs.isNotEmpty ? await _loadArt(songs.first.numericId) : null) ??
        await ArtworkNotifier.queryArtworkHighRes(
          artId,
          type: ArtworkType.ALBUM,
        ) ??
        await _loadArt(artId);
    final pal = await _paletteFor(
      art,
      null,
      palette,
    ); // id de álbum ≠ id de música no cache
    final totalDur = songs.fold<Duration>(
      Duration.zero,
      (s, x) => s + x.duration,
    );
    if (!context.mounted) return;

    await _renderAndShare(
      context: context,
      kind: _PosterKind.album,
      title: album.name,
      subtitle: album.artist,
      meta: [
        if (album.year != null) '${album.year}',
        '${songs.length} ${songs.length == 1 ? "faixa" : "faixas"}',
        _fmtDuration(totalDur),
      ].join('  ·  '),
      art: art,
      palette: pal,
      shareText: '📀 ${album.name} — ${album.artist}',
    );
  }

  static Future<void> shareArtist({
    required BuildContext context,
    required Artist artist,
    required List<Song> songs,
    ArtworkPalette? palette,
    String? photoUrl,
  }) async {
    final artId = songs.isNotEmpty ? songs.first.numericId : 0;
    // Foto do artista (a mesma do cabeçalho, já em cache); a capa da 1.ª
    // música só quando não há foto.
    final art = await _loadUrl(photoUrl) ?? await _loadArt(artId);
    final pal = await _paletteFor(art, artId, palette);
    if (!context.mounted) return;

    await _renderAndShare(
      context: context,
      kind: _PosterKind.artist,
      title: artist.name,
      subtitle:
          '${artist.songCount} ${artist.songCount == 1 ? "música" : "músicas"}'
          '  ·  ${artist.albumCount} ${artist.albumCount == 1 ? "álbum" : "álbuns"}',
      meta: null,
      art: art,
      palette: pal,
      shareText: '🎤 ${artist.name} — via Constanza',
    );
  }

  static Future<void> sharePlaylist({
    required BuildContext context,
    required Playlist playlist,
    required List<Song> songs,
    ArtworkPalette? palette,
  }) async {
    Uint8List? art;
    if (playlist.hasCustomImage) {
      try {
        final f = File(playlist.imagePath!);
        if (await f.exists()) art = await f.readAsBytes();
      } catch (_) {}
    }
    final firstId = songs.isNotEmpty ? songs.first.numericId : 0;
    art ??= await _loadArt(firstId);
    final pal = await _paletteFor(
      art,
      playlist.hasCustomImage ? null : firstId,
      palette,
    );

    final totalDur = songs.fold<Duration>(
      Duration.zero,
      (s, x) => s + x.duration,
    );
    if (!context.mounted) return;

    await _renderAndShare(
      context: context,
      kind: _PosterKind.playlist,
      title: playlist.name,
      subtitle:
          '${songs.length} ${songs.length == 1 ? "música" : "músicas"}'
          '  ·  ${_fmtDuration(totalDur)}',
      meta: playlist.description,
      art: art,
      palette: pal,
      shareText: [
        '🎶 ${playlist.name}',
        for (final (i, s) in songs.take(10).indexed)
          '${i + 1}. ${s.title} — ${s.artist}',
        'via Constanza Músicas',
      ].join('\n'),
      tracks: songs,
    );
  }

  static Future<void> shareLyrics({
    required BuildContext context,
    required Song song,
    required List<LyricLine> lines,
    int? highlightIndex,
    ArtworkPalette? palette,
  }) async {
    if (lines.isEmpty) {
      await shareSongs(context: context, songs: [song], palette: palette);
      return;
    }
    final art = await _loadArt(song.numericId);
    final pal = await _paletteFor(art, song.numericId, palette);
    // Índice da linha atual dentro da letra sem linhas vazias — é sobre
    // essa lista que cada modelo recorta o seu trecho.
    var clean = lines.where((l) => !l.isEmpty).toList();
    if (clean.isEmpty) {
      if (context.mounted) {
        await shareSongs(context: context, songs: [song], palette: palette);
      }
      return;
    }
    int? hl;
    if (highlightIndex != null &&
        highlightIndex >= 0 &&
        highlightIndex < lines.length) {
      final i = clean.indexOf(lines[highlightIndex]);
      if (i >= 0) hl = i;
    }
    if (!context.mounted) return;

    // Com tradução guardada: original, tradução ou as duas na imagem.
    final tr = LyricsTranslationService.load(song.id);
    if (tr != null) {
      final aligned = tr.alignTo([for (final l in clean) l.text]);
      final mode = await _askTranslationMode(context);
      if (mode == null || !context.mounted) return;
      if (mode != TranslationMode.off) {
        clean = [
          for (var i = 0; i < clean.length; i++)
            if (aligned[i] == null || aligned[i]!.trim().isEmpty)
              clean[i]
            else
              clean[i].copyWith(
                text: mode == TranslationMode.only
                    ? aligned[i]!.trim()
                    : '${clean[i].text.trim()}$_trMark${aligned[i]!.trim()}',
              ),
        ];
      }
    }

    await _renderAndShare(
      context: context,
      kind: _PosterKind.lyrics,
      title: song.title,
      subtitle: song.artist,
      meta: song.album.isNotEmpty ? song.album : null,
      art: art,
      palette: pal,
      lyricsLines: clean,
      lyricsHighlight: hl,
      shareText: '🎵 ${song.title} — ${song.artist}\nvia Constanza Músicas',
    );
  }

  /// Idioma do texto na imagem; null = cancelou.
  static Future<TranslationMode?> _askTranslationMode(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return showModalBottomSheet<TranslationMode>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                l10n.shareLyricsLangTitle,
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
            ),
            for (final (m, icon, label) in [
              (
                TranslationMode.off,
                Icons.notes_rounded,
                l10n.shareLyricsLangOriginal,
              ),
              (
                TranslationMode.only,
                Icons.translate_rounded,
                l10n.shareLyricsLangTranslation,
              ),
              (
                TranslationMode.both,
                Icons.view_agenda_outlined,
                l10n.shareLyricsLangBoth,
              ),
            ])
              ListTile(
                leading: Icon(icon),
                title: Text(label),
                onTap: () => Navigator.pop(ctx, m),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// Retrospetiva do mês: resumo, artista do mês e a frase mais ouvida.
  static Future<void> shareRecap({
    required BuildContext context,
    required MonthRecap recap,
    required String monthLabel,
  }) async {
    if (recap.songs.isEmpty) return;
    const decodeBytes = _decodeArt;

    Future<ui.Image?> decode(int id) async => decodeBytes(await _loadArt(id));

    final top = recap.songs.first;
    final topArtist = recap.artists.firstOrNull;
    final line = recap.topLine;
    final topBytes = await _loadArt(top.numericId);
    final palette = await _paletteFromBytes(topBytes, top.numericId);
    final images = <ui.Image>[];
    ui.Image? keep(ui.Image? i) {
      if (i != null) images.add(i);
      return i;
    }

    final topArt = keep(await decodeBytes(topBytes));
    final artistArt = topArtist == null
        ? null
        : keep(await decode(topArtist.topSongNumericId));
    final lineArt = line == null
        ? null
        : keep(await decode(line.song.numericId));
    if (!context.mounted) {
      for (final i in images) {
        i.dispose();
      }
      return;
    }

    final templates = <_PosterTemplate>[
      _PosterTemplate(
        'Resumo',
        Icons.insights_rounded,
        _RecapSummaryPoster(
          recap: recap,
          monthLabel: monthLabel,
          palette: palette,
          artImage: topArt,
        ),
      ),
      if (topArtist != null)
        _PosterTemplate(
          'Artista',
          Icons.person_rounded,
          _RecapArtistPoster(
            recap: recap,
            monthLabel: monthLabel,
            palette: palette,
            artImage: artistArt,
          ),
        ),
      if (line != null)
        _PosterTemplate(
          'Frase',
          Icons.format_quote_rounded,
          _RecapLinePoster(
            line: line,
            monthLabel: monthLabel,
            palette: palette,
            artImage: lineArt,
          ),
        ),
    ];

    try {
      await _previewAndShare(
        context: context,
        templates: templates,
        palette: palette,
        shareText: 'O meu $monthLabel em música — via Constanza Músicas',
      );
    } finally {
      for (final i in images) {
        i.dispose();
      }
    }
  }

  /// Vários momentos num só poster (seleção múltipla na página Momentos).
  /// Com um só momento usa os modelos de letra, que lhe dão mais destaque.
  static Future<void> shareMoments({
    required BuildContext context,
    required List<MomentQuote> moments,
    required String heading,
  }) async {
    if (moments.isEmpty) return;
    final first = moments.first;
    final bytes = await _loadArt(first.songNumericId);
    final palette = await _paletteFromBytes(bytes, first.songNumericId);
    final art = await _decodeArt(bytes);
    if (!context.mounted) {
      art?.dispose();
      return;
    }
    final shown = moments.take(4).toList();
    try {
      await _previewAndShare(
        context: context,
        templates: [
          _PosterTemplate(
            'Coleção',
            Icons.bookmarks_rounded,
            _MomentsListPoster(
              moments: shown,
              extra: moments.length - shown.length,
              heading: heading,
              palette: palette,
              artImage: art,
            ),
          ),
          _PosterTemplate(
            'Destaque',
            Icons.format_quote_rounded,
            _MomentsFeaturePoster(
              moments: shown,
              heading: heading,
              palette: palette,
              artImage: art,
            ),
          ),
        ],
        palette: palette,
        shareText: [
          for (final m in moments) '“${m.text}” — ${m.title}, ${m.artist}',
          'via Constanza Músicas',
        ].join('\n'),
      );
    } finally {
      art?.dispose();
    }
  }

  // ── Núcleo ─────────────────────────────────────────────────

  static Future<void> _renderAndShare({
    required BuildContext context,
    required _PosterKind kind,
    required String title,
    required String subtitle,
    String? meta,
    Uint8List? art,
    required ArtworkPalette palette,
    required String shareText,
    List<LyricLine>? lyricsLines,
    int? lyricsHighlight,
    List<Song>? tracks,
  }) async {
    // Decodifica em alta resolução. Sem targetWidth → mantém o tamanho
    // original (até 1024px, conforme queryArtworkHighRes), evitando
    // upscaling pixelado.
    final artImage = await _decodeArt(art);

    // Cada modelo é um poster 1080×1920 completo; a tela de pré-visualização
    // mostra-os reduzidos e captura o escolhido no tamanho real.
    final templates = <_PosterTemplate>[
      if (kind == _PosterKind.lyrics) ...[
        _PosterTemplate(
          'Cartão',
          Icons.style_rounded,
          _LyricsCardPoster(
            title: title,
            subtitle: subtitle,
            palette: palette,
            artImage: artImage,
            window: _pickLyricsWindow(
              lyricsLines ?? const [],
              lyricsHighlight,
              maxLines: 5,
            ),
          ),
        ),
        _PosterTemplate(
          'Citação',
          Icons.format_quote_rounded,
          _LyricsQuotePoster(
            title: title,
            subtitle: subtitle,
            palette: palette,
            artImage: artImage,
            window: _pickLyricsWindow(
              lyricsLines ?? const [],
              lyricsHighlight,
              maxLines: 2,
              highlightFirst: true,
            ),
          ),
        ),
      ] else ...[
        // Playlists (incluindo Tocadas recentemente / Mais tocadas): a lista
        // das músicas vem primeiro — é o que se quer mostrar.
        if (tracks != null && tracks.isNotEmpty)
          _PosterTemplate(
            'Lista',
            Icons.format_list_numbered_rounded,
            _TrackListPoster(
              title: title,
              subtitle: subtitle,
              tracks: tracks,
              palette: palette,
              artImage: artImage,
            ),
          ),
        _PosterTemplate(
          'Capa',
          Icons.crop_square_rounded,
          _CoverPoster(
            kind: kind,
            title: title,
            subtitle: subtitle,
            meta: meta,
            palette: palette,
            artImage: artImage,
          ),
        ),
        if (kind != _PosterKind.artist)
          _PosterTemplate(
            'Vinil',
            Icons.album_rounded,
            _VinylPoster(
              kind: kind,
              title: title,
              subtitle: subtitle,
              meta: meta,
              palette: palette,
              artImage: artImage,
            ),
          ),
        _PosterTemplate(
          'Editorial',
          Icons.view_agenda_rounded,
          _SongPoster(
            kind: kind,
            title: title,
            subtitle: subtitle,
            meta: meta,
            palette: palette,
            artImage: artImage,
          ),
        ),
      ],
    ];

    if (!context.mounted) {
      artImage?.dispose();
      return;
    }
    try {
      await _previewAndShare(
        context: context,
        templates: templates,
        palette: palette,
        shareText: shareText,
      );
    } finally {
      artImage?.dispose();
    }
  }

  /// Abre a pré-visualização dos modelos e partilha o PNG do escolhido.
  static Future<void> _previewAndShare({
    required BuildContext context,
    required List<_PosterTemplate> templates,
    required ArtworkPalette palette,
    required String shareText,
  }) async {
    if (!context.mounted) return;
    // Ícone já decodificado: aparece no primeiro frame do preview e da captura.
    await precacheImage(const AssetImage(_appIconAsset), context);
    if (!context.mounted) return;
    final png = await Navigator.of(context).push<Uint8List>(
      PageRouteBuilder(
        opaque: true,
        transitionDuration: const Duration(milliseconds: 320),
        pageBuilder: (_, _, _) =>
            _PosterPreviewPage(templates: templates, palette: palette),
        transitionsBuilder: (_, anim, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
          child: child,
        ),
      ),
    );

    // Fechou sem partilhar.
    if (png == null || png.isEmpty) return;

    final tmp = await getTemporaryDirectory();
    final file = File(
      '${tmp.path}/constanza_${DateTime.now().millisecondsSinceEpoch}.png',
    );
    await file.writeAsBytes(png);

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'image/png')],
        text: shareText,
      ),
    );
  }

  /// Todos os modelos, prontos a renderizar — usado pelo teste que gera as
  /// imagens de referência dos posters (test/share_posters_test.dart).
  @visibleForTesting
  static Map<String, Widget> debugPosters({
    required ui.Image? art,
    required ArtworkPalette palette,
    required List<LyricLine> lyrics,
  }) {
    const title = 'Nome da Música Bastante Longo';
    const artist = 'Artista Convidado';
    const meta = 'Álbum de Estreia  ·  3:45';
    final w5 = _pickLyricsWindow(lyrics, 3, maxLines: 5);
    final w2 = _pickLyricsWindow(lyrics, 3, maxLines: 2, highlightFirst: true);
    return {
      'capa': _CoverPoster(
        kind: _PosterKind.song,
        title: title,
        subtitle: artist,
        meta: meta,
        palette: palette,
        artImage: art,
      ),
      'vinil': _VinylPoster(
        kind: _PosterKind.album,
        title: title,
        subtitle: artist,
        meta: meta,
        palette: palette,
        artImage: art,
      ),
      'editorial': _SongPoster(
        kind: _PosterKind.song,
        title: title,
        subtitle: artist,
        meta: meta,
        palette: palette,
        artImage: art,
      ),
      'letra_cartao': _LyricsCardPoster(
        title: title,
        subtitle: artist,
        palette: palette,
        artImage: art,
        window: w5,
      ),
      'letra_citacao': _LyricsQuotePoster(
        title: title,
        subtitle: artist,
        palette: palette,
        artImage: art,
        window: w2,
      ),
    };
  }

  /// Envolve um poster como na captura real (tom claro/escuro, 1080×1920).
  @visibleForTesting
  static Widget debugFrame(Widget poster, {required bool light}) => SizedBox(
    width: _w,
    height: _h,
    child: _PosterTone(light: light, child: poster),
  );

  // ── Helpers ────────────────────────────────────────────────

  /// Imagem de rede via a cache do CachedNetworkImage (sem novo download
  /// quando já foi mostrada). Null se falhar ou demorar.
  static Future<Uint8List?> _loadUrl(String? url) async {
    if (url == null || url.isEmpty) return null;
    try {
      final file = await DefaultCacheManager()
          .getSingleFile(url)
          .timeout(const Duration(seconds: 8));
      final bytes = await file.readAsBytes();
      return bytes.isEmpty ? null : bytes;
    } catch (e) {
      debugPrint('[Share] artist photo failed: $e');
      return null;
    }
  }

  /// Carrega artwork em alta resolução para o poster.
  static Future<Uint8List?> _loadArt(int id) async {
    if (id == 0) return null;
    // A capa embebida no ficheiro vem no tamanho original; a miniatura do
    // MediaStore é reescalada (e recomprimida) e ficava esborratada no poster.
    if (Platform.isAndroid) {
      final original = await MediaTagService.extractArtwork(
        'content://media/external/audio/media/$id',
      ).timeout(const Duration(seconds: 6), onTimeout: () => null);
      if (original != null && original.length > 1024) return original;
    }
    return ArtworkNotifier.queryArtworkHighRes(id);
  }

  /// Decodifica a capa no tamanho original, mas limitada a 1600px no lado
  /// maior: capas embebidas de 3000px+ gastariam dezenas de MB sem ganho
  /// visível (o maior uso no poster é ~1150px na exportação).
  static Future<ui.Image?> _decodeArt(Uint8List? bytes) async {
    if (bytes == null || bytes.isEmpty) return null;
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      final desc = await ui.ImageDescriptor.encoded(buffer);
      // Maior uso no poster: 1440px (Editorial) na exportação 2K.
      const maxSide = 2048;
      final big = desc.width > maxSide || desc.height > maxSide;
      final codec = await desc.instantiateCodec(
        targetWidth: big && desc.width >= desc.height ? maxSide : null,
        targetHeight: big && desc.height > desc.width ? maxSide : null,
      );
      final frame = await codec.getNextFrame();
      codec.dispose();
      desc.dispose();
      buffer.dispose();
      return frame.image;
    } catch (_) {
      return null;
    }
  }

  /// Cores do poster: SEMPRE as da capa partilhada. A paleta recebida é a da
  /// música a tocar — ao partilhar outro álbum/artista/playlist punha um rosa
  /// por cima de uma capa verde. Só serve quando não há capa.
  static Future<ArtworkPalette> _paletteFor(
    Uint8List? art,
    int? id,
    ArtworkPalette? fallback,
  ) async {
    if (art == null || art.isEmpty) return fallback ?? ArtworkPalette.fallback;
    return _paletteFromBytes(art, id);
  }

  static Future<ArtworkPalette> _paletteFromBytes(
    Uint8List? bytes,
    int? id,
  ) async {
    if (bytes == null || bytes.isEmpty) return ArtworkPalette.fallback;
    final p = await ArtworkNotifier.extractPalette(bytes, songId: id);
    return p ?? ArtworkPalette.fallback;
  }

  static String _fmtDuration(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    if (h > 0) return '${h}h${m > 0 ? " ${m}min" : ""}';
    return '$m min';
  }

  static ({List<LyricLine> lines, int highlight}) _pickLyricsWindow(
    List<LyricLine> all,
    int? around, {
    int maxLines = 6,
    // true: o trecho começa na linha atual (citação); false: centra nela.
    bool highlightFirst = false,
  }) {
    final clean = all.where((l) => !l.isEmpty).toList();
    if (clean.isEmpty) return (lines: const [], highlight: -1);
    if (clean.length <= maxLines) {
      final hl = around != null && around >= 0 && around < clean.length
          ? around
          : (clean.length / 2).floor();
      return (lines: clean, highlight: hl);
    }
    final pivot = (around != null && around >= 0 && around < clean.length)
        ? around
        : (clean.length / 2).floor();
    var start = highlightFirst ? pivot : pivot - (maxLines ~/ 2);
    if (start < 0) start = 0;
    var end = start + maxLines;
    if (end > clean.length) {
      end = clean.length;
      start = end - maxLines;
    }
    return (lines: clean.sublist(start, end), highlight: pivot - start);
  }
}

// ============================================================
// PRÉ-VISUALIZAÇÃO — escolhe o modelo e captura em 1080×1920
// ============================================================

class _PosterTemplate {
  const _PosterTemplate(this.label, this.icon, this.poster);
  final String label;
  final IconData icon;
  final Widget poster;
}

/// Mostra os modelos reduzidos (deslizar troca) e devolve o PNG do escolhido.
class _PosterPreviewPage extends StatefulWidget {
  const _PosterPreviewPage({required this.templates, required this.palette});
  final List<_PosterTemplate> templates;
  final ArtworkPalette palette;

  @override
  State<_PosterPreviewPage> createState() => _PosterPreviewPageState();
}

class _PosterPreviewPageState extends State<_PosterPreviewPage> {
  late final PageController _pages = PageController(viewportFraction: 0.84);
  late final List<GlobalKey> _keys = [
    for (final _ in widget.templates) GlobalKey(),
  ];
  int _index = 0;
  bool _busy = false;

  /// Tom dos posters: começa igual ao tema do app; o utilizador troca no ☀/☾.
  bool? _light;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  /// Captura "ultra": 1440×2560 (2K, 9:16) renderizado direto nessa
  /// resolução — sem redução posterior, logo texto e capa ficam nítidos.
  /// Render em faixas horizontais pequenas: uma textura única grande saía
  /// com blocos em falta (xadrez) em GPUs móveis. As faixas são lidas em
  /// RGBA e coladas no CPU; o PNG final é sem perdas.
  /// Se algo falhar, cai para a captura simples em 1080×1920.
  static Future<Uint8List?> _captureUltra(
    RenderRepaintBoundary boundary,
  ) async {
    final size = boundary.size;
    if (size.isEmpty) return null;
    const outW = ShareService._ultraW;
    final ratio = outW / size.width;
    final outH = (size.height * ratio).round();
    try {
      // ignore: invalid_use_of_protected_member
      final layer = boundary.layer! as OffsetLayer;
      const strips = 5;
      final stripLogical = size.height / strips;
      final pixels = Uint8List(outW * outH * 4);
      var y0 = 0;
      for (var s = 0; s < strips; s++) {
        final top = stripLogical * s;
        final y1 = s == strips - 1
            ? outH
            : (stripLogical * (s + 1) * ratio).round();
        final h = y1 - y0;
        if (h <= 0) continue;
        final strip = await _stableStrip(
          layer,
          Rect.fromLTWH(0, top, size.width, h / ratio),
          ratio,
        );
        if (strip == null) throw StateError('faixa $s instável');
        final (src, iw, ih) = strip;
        final rows = ih < h ? ih : h;
        final rowBytes = (iw < outW ? iw : outW) * 4;
        for (var r = 0; r < rows; r++) {
          pixels.setRange(
            ((y0 + r) * outW) * 4,
            ((y0 + r) * outW) * 4 + rowBytes,
            src,
            r * iw * 4,
          );
        }
        y0 = y1;
      }
      final png = await _encodePng(pixels, outW, outH);
      if (png != null) return png;
    } catch (e) {
      debugPrint('[Share] ultra capture failed, fallback 1080p: $e');
    }
    // Recurso: 1080×1920 numa só leitura, também validada.
    try {
      // ignore: invalid_use_of_protected_member
      final layer = boundary.layer! as OffsetLayer;
      final ratio = ShareService._w / size.width;
      final full = await _stableStrip(layer, Offset.zero & size, ratio);
      if (full == null) return null;
      final (px, w, h) = full;
      return await _encodePng(px, w, h);
    } catch (e) {
      debugPrint('[Share] fallback capture failed: $e');
      return null;
    }
  }

  /// Renderiza [rect] e lê os pixels; em certas GPUs (Impeller) a leitura
  /// devolve às vezes uma textura antiga/incompleta — faixas repetidas,
  /// blocos pretos ou xadrez. Por isso cada faixa é lida duas vezes, após
  /// o fim do frame, e só é aceite quando as duas leituras são idênticas.
  static Future<(Uint8List, int, int)?> _stableStrip(
    OffsetLayer layer,
    Rect rect,
    double ratio,
  ) async {
    Uint8List? prev;
    for (var attempt = 0; attempt < 6; attempt++) {
      await WidgetsBinding.instance.endOfFrame;
      final img = await layer.toImage(rect, pixelRatio: ratio);
      final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      final w = img.width, h = img.height;
      img.dispose();
      if (data == null) continue;
      final cur = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      if (prev != null && _sameBytes(prev, cur)) return (cur, w, h);
      prev = Uint8List.fromList(cur);
      // Dá tempo à GPU antes de tentar de novo.
      await Future<void>.delayed(Duration(milliseconds: 16 + attempt * 30));
    }
    return null;
  }

  static bool _sameBytes(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    if (a.length % 8 == 0 &&
        a.offsetInBytes % 8 == 0 &&
        b.offsetInBytes % 8 == 0) {
      final x = a.buffer.asUint64List(a.offsetInBytes, a.length ~/ 8);
      final y = b.buffer.asUint64List(b.offsetInBytes, b.length ~/ 8);
      for (var i = 0; i < x.length; i++) {
        if (x[i] != y[i]) return false;
      }
      return true;
    }
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static Future<Uint8List?> _encodePng(Uint8List px, int w, int h) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(px);
    final desc = ui.ImageDescriptor.raw(
      buffer,
      width: w,
      height: h,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final codec = await desc.instantiateCodec();
    final frame = await codec.getNextFrame();
    codec.dispose();
    desc.dispose();
    buffer.dispose();
    final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
    frame.image.dispose();
    return png?.buffer.asUint8List();
  }

  Future<void> _share() async {
    if (_busy) return;
    setState(() => _busy = true);
    Uint8List? png;
    try {
      final boundary =
          _keys[_index].currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary != null) {
        // O poster é montado em 1080×1920 lógicos (o FittedBox só reduz na
        // tela) e renderizado diretamente em 2K, por faixas.
        png = await _captureUltra(boundary);
      }
    } catch (e) {
      debugPrint('[Share] poster capture failed: $e');
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (png == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível gerar o poster')),
      );
      return;
    }
    Navigator.of(context).pop(png);
  }

  @override
  Widget build(BuildContext context) {
    final light = _light ??= Theme.of(context).brightness == Brightness.light;
    final accent = _readableAccent(widget.palette.vibrant);
    final bg = HSLColor.fromColor(widget.palette.dominant);
    final base = bg.withLightness((bg.lightness * 0.18).clamp(0.04, 0.10));
    final many = widget.templates.length > 1;

    return Scaffold(
      backgroundColor: base.toColor(),
      body: Stack(
        children: [
          // Brilho suave da cor da capa atrás do preview.
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0, -0.2),
                  radius: 1.1,
                  colors: [
                    widget.palette.dominant.withValues(alpha: 0.35),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 16, 0),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Fechar',
                        icon: const Icon(Icons.close_rounded),
                        color: Colors.white,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: 4),
                      const Expanded(
                        child: Text(
                          'Partilhar como poster',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: light ? 'Poster escuro' : 'Poster claro',
                        icon: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 260),
                          transitionBuilder: (c, a) => RotationTransition(
                            turns: Tween(begin: 0.75, end: 1.0).animate(a),
                            child: FadeTransition(opacity: a, child: c),
                          ),
                          child: Icon(
                            light
                                ? Icons.dark_mode_rounded
                                : Icons.light_mode_rounded,
                            key: ValueKey(light),
                          ),
                        ),
                        color: Colors.white,
                        onPressed: () => setState(() => _light = !light),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: PageView.builder(
                    controller: _pages,
                    itemCount: widget.templates.length,
                    physics: many
                        ? const BouncingScrollPhysics()
                        : const NeverScrollableScrollPhysics(),
                    onPageChanged: (i) => setState(() => _index = i),
                    itemBuilder: (_, i) => AnimatedBuilder(
                      animation: _pages,
                      builder: (_, child) {
                        final page =
                            _pages.hasClients && _pages.position.haveDimensions
                            ? _pages.page ?? _index.toDouble()
                            : _index.toDouble();
                        final t = (1 - (page - i).abs()).clamp(0.0, 1.0);
                        return Transform.scale(
                          scale: 0.9 + 0.1 * t,
                          child: Opacity(
                            opacity: 0.45 + 0.55 * t,
                            child: child,
                          ),
                        );
                      },
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: ShareService._w / ShareService._h,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(22),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.55),
                                  blurRadius: 40,
                                  offset: const Offset(0, 18),
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(22),
                              child: FittedBox(
                                child: MediaQuery(
                                  // Poster idêntico em qualquer aparelho.
                                  data: MediaQuery.of(
                                    context,
                                  ).copyWith(textScaler: TextScaler.noScaling),
                                  child: RepaintBoundary(
                                    key: _keys[i],
                                    child: SizedBox(
                                      width: ShareService._w,
                                      height: ShareService._h,
                                      child: _PosterTone(
                                        light: light,
                                        child: widget.templates[i].poster,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                if (many)
                  SizedBox(
                    height: 44,
                    // Encolhe em telas estreitas em vez de transbordar.
                    child: FittedBox(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < widget.templates.length; i++)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                              ),
                              child: _TemplateChip(
                                label: widget.templates[i].label,
                                icon: widget.templates[i].icon,
                                selected: i == _index,
                                accent: accent,
                                onTap: () => _pages.animateToPage(
                                  i,
                                  duration: const Duration(milliseconds: 380),
                                  curve: Curves.easeOutCubic,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 18, 24, 20),
                  child: SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: Colors.black,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(28),
                        ),
                        textStyle: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed: _busy ? null : _share,
                      // Ícone estático durante a captura: um spinner animado
                      // força frames contínuos e corrompia a leitura da GPU.
                      icon: Icon(
                        _busy
                            ? Icons.hourglass_top_rounded
                            : Icons.ios_share_rounded,
                      ),
                      label: Text(_busy ? 'A preparar…' : 'Partilhar'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TemplateChip extends StatelessWidget {
  const _TemplateChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.accent,
    required this.onTap,
  });
  final String label;
  final IconData icon;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: selected
              ? Colors.white.withValues(alpha: 0.16)
              : Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: selected ? accent : Colors.white.withValues(alpha: 0.10),
            width: 1.4,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 18,
              color: selected ? accent : Colors.white.withValues(alpha: 0.6),
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                color: Colors.white.withValues(alpha: selected ? 1 : 0.6),
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Garante que a cor de destaque se lê sobre fundo escuro.
Color _readableAccent(Color c) {
  final hsl = HSLColor.fromColor(c);
  return hsl
      .withLightness(hsl.lightness.clamp(0.55, 0.78))
      .withSaturation(hsl.saturation.clamp(0.35, 1.0))
      .toColor();
}

/// Fundo quase preto com o tom da capa.
Color _deepBase(Color c, {double max = 0.10}) {
  final hsl = HSLColor.fromColor(c);
  return hsl
      .withLightness((hsl.lightness * 0.14).clamp(0.03, max))
      .withSaturation((hsl.saturation * 0.8).clamp(0.0, 0.6))
      .toColor();
}

/// Artwork ou, sem capa, um gradiente com as cores da paleta.
class _Art extends StatelessWidget {
  const _Art({required this.image, required this.palette});
  final ui.Image? image;
  final ArtworkPalette palette;

  @override
  Widget build(BuildContext context) {
    if (image != null) {
      return RawImage(
        image: image,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.high,
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            palette.secondary ?? palette.muted,
            palette.vibrant,
            palette.dominant,
          ],
        ),
      ),
      // Nota proporcional ao tamanho: serve à capa grande e à miniatura.
      child: FractionallySizedBox(
        widthFactor: 0.32,
        heightFactor: 0.32,
        child: FittedBox(
          child: Icon(
            Icons.music_note_rounded,
            color: Colors.white.withValues(alpha: 0.35),
          ),
        ),
      ),
    );
  }
}

/// Rótulo pequeno em maiúsculas com o tipo do conteúdo.
String _kindLabel(_PosterKind kind) => switch (kind) {
  _PosterKind.song => 'A OUVIR AGORA',
  _PosterKind.album => 'ÁLBUM',
  _PosterKind.artist => 'ARTISTA',
  _PosterKind.playlist => 'PLAYLIST',
  _PosterKind.lyrics => 'LETRA',
};

// ============================================================
// TOM DO POSTER — claro ou escuro (segue o tema; trocável na pré-visualização)
// ============================================================

class _PosterTone extends InheritedWidget {
  const _PosterTone({required this.light, required super.child});
  final bool light;

  static bool isLight(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PosterTone>()?.light ?? false;

  @override
  bool updateShouldNotify(_PosterTone old) => old.light != light;
}

/// Cor da "tinta" (texto, ícones, filetes): branco no escuro, grafite no claro.
Color _ink(BuildContext context) =>
    _PosterTone.isLight(context) ? const Color(0xFF17151C) : Colors.white;

/// Fundo do poster com o tom da capa: quase preto no escuro, papel no claro.
Color _toneBase(BuildContext context, Color c, {double max = 0.10}) {
  if (!_PosterTone.isLight(context)) return _deepBase(c, max: max);
  final hsl = HSLColor.fromColor(c);
  return hsl
      .withLightness(0.95)
      .withSaturation((hsl.saturation * 0.35).clamp(0.0, 0.3))
      .toColor();
}

/// Cor de destaque legível sobre o fundo do tom atual.
Color _toneAccent(BuildContext context, Color c) {
  if (!_PosterTone.isLight(context)) return _readableAccent(c);
  final hsl = HSLColor.fromColor(c);
  return hsl
      .withLightness(hsl.lightness.clamp(0.28, 0.44))
      .withSaturation(hsl.saturation.clamp(0.4, 1.0))
      .toColor();
}

// ============================================================
// MODELO "CAPA" — capa em destaque sobre fundo desfocado
// ============================================================

class _CoverPoster extends StatelessWidget {
  const _CoverPoster({
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.meta,
    required this.palette,
    required this.artImage,
  });

  final _PosterKind kind;
  final String title;
  final String subtitle;
  final String? meta;
  final ArtworkPalette palette;
  final ui.Image? artImage;

  static const double _card = 860;

  @override
  Widget build(BuildContext context) {
    final base = _toneBase(context, palette.dominant);
    final accent = _readableAccent(palette.vibrant);
    final accentOnTone = _toneAccent(context, palette.vibrant);
    final round = kind == _PosterKind.artist;

    return Stack(
      fit: StackFit.expand,
      children: [
        Container(color: base),
        // Capa ampliada e muito desfocada: o fundo tem a "cor" da música.
        if (artImage != null)
          Opacity(
            opacity: 0.85,
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(
                sigmaX: 110,
                sigmaY: 110,
                tileMode: TileMode.clamp,
              ),
              child: Transform.scale(
                scale: 1.4,
                child: RawImage(image: artImage, fit: BoxFit.cover),
              ),
            ),
          ),
        // Escurece de cima para baixo para o texto ler bem.
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                base.withValues(alpha: 0.35),
                base.withValues(alpha: 0.55),
                base.withValues(alpha: 0.92),
                base,
              ],
              stops: const [0.0, 0.42, 0.72, 1.0],
            ),
          ),
        ),
        const _Grain(),

        // Conteúdo numa coluna: o espaço livre reparte-se acima e abaixo do
        // bloco capa+texto, em vez de sobrar todo no fundo do poster.
        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(90, 140, 90, 100),
            child: Column(
              children: [
                _KindPill(label: _kindLabel(kind), accent: accent),
                const Spacer(flex: 2),
                SizedBox.square(
                  dimension: _card,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: round ? BoxShape.circle : BoxShape.rectangle,
                      borderRadius: round ? null : BorderRadius.circular(44),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.5),
                          blurRadius: 90,
                          offset: const Offset(0, 40),
                        ),
                        BoxShadow(
                          color: palette.vibrant.withValues(alpha: 0.30),
                          blurRadius: 140,
                          spreadRadius: -20,
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(
                        round ? _card / 2 : 44,
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          _Art(image: artImage, palette: palette),
                          // Fio de luz na borda, como em vidro.
                          DecoratedBox(
                            decoration: BoxDecoration(
                              shape: round
                                  ? BoxShape.circle
                                  : BoxShape.rectangle,
                              borderRadius: round
                                  ? null
                                  : BorderRadius.circular(44),
                              border: Border.all(
                                color: _ink(context).withValues(alpha: 0.14),
                                width: 2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 84),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _ink(context),
                    fontSize: 86,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -2.6,
                    height: 1.02,
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: accentOnTone,
                    fontSize: 44,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.6,
                  ),
                ),
                if (meta != null && meta!.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Text(
                    meta!.toUpperCase(),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _ink(context).withValues(alpha: 0.55),
                      fontSize: 27,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 2.4,
                    ),
                  ),
                ],
                const Spacer(flex: 3),
                const _BrandMark(),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ============================================================
// MODELO "VINIL" — capa como capa de disco, vinil saindo
// ============================================================

class _VinylPoster extends StatelessWidget {
  const _VinylPoster({
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.meta,
    required this.palette,
    required this.artImage,
  });

  final _PosterKind kind;
  final String title;
  final String subtitle;
  final String? meta;
  final ArtworkPalette palette;
  final ui.Image? artImage;

  // Disco cabe inteiro no canvas: sai ~55 % para fora da capa.
  static const double _sleeve = 640;
  static const double _disc = 620;
  static const double _top = 380;

  @override
  Widget build(BuildContext context) {
    final base = _toneBase(context, palette.dominant, max: 0.12);
    final accent = _readableAccent(palette.vibrant);

    return Stack(
      fit: StackFit.expand,
      children: [
        Container(color: base),
        // Luz de palco atrás do disco.
        Positioned(
          top: _top - 260,
          left: 80,
          width: 1200,
          height: 1200,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  palette.vibrant.withValues(alpha: 0.38),
                  palette.vibrant.withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
        ),
        const _Grain(),

        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(90, 120, 90, 70),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _KindPill(label: _kindLabel(kind), accent: accent),
                    const Spacer(),
                    const _BrandMark(compact: true),
                  ],
                ),
                const Spacer(flex: 2),
                // Capa com o disco a sair para a direita.
                SizedBox(
                  height: _sleeve,
                  width: double.infinity,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        top: (_sleeve - _disc) / 2,
                        left: _sleeve - _disc * 0.45,
                        width: _disc,
                        height: _disc,
                        child: _VinylDisc(artImage: artImage, palette: palette),
                      ),
                      Positioned(
                        top: 0,
                        left: 0,
                        width: _sleeve,
                        height: _sleeve,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.6),
                                blurRadius: 60,
                                offset: const Offset(18, 30),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                _Art(image: artImage, palette: palette),
                                // Brilho de capa plastificada.
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        Colors.white.withValues(alpha: 0.16),
                                        Colors.transparent,
                                        Colors.black.withValues(alpha: 0.18),
                                      ],
                                      stops: const [0.0, 0.45, 1.0],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 120),
                Container(
                  width: 72,
                  height: 7,
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(height: 36),
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _ink(context),
                    fontSize: 108,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -3.2,
                    height: 0.98,
                  ),
                ),
                const SizedBox(height: 26),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _toneAccent(context, palette.vibrant),
                    fontSize: 46,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.6,
                  ),
                ),
                if (meta != null && meta!.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Text(
                    meta!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _ink(context).withValues(alpha: 0.6),
                      fontSize: 30,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
                const Spacer(flex: 3),
                Container(
                  height: 1.5,
                  color: _ink(context).withValues(alpha: 0.14),
                ),
                const SizedBox(height: 34),
                Text(
                  'CONSTANZA MÚSICAS',
                  style: TextStyle(
                    color: _ink(context).withValues(alpha: 0.6),
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Disco de vinil: sulcos, reflexo e selo central com a capa.
class _VinylDisc extends StatelessWidget {
  const _VinylDisc({required this.artImage, required this.palette});
  final ui.Image? artImage;
  final ArtworkPalette palette;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (_, c) {
        final d = c.maxWidth;
        final label = d * 0.36;
        return Stack(
          alignment: Alignment.center,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.6),
                    blurRadius: 50,
                    offset: const Offset(10, 24),
                  ),
                ],
              ),
              child: CustomPaint(
                size: Size.square(d),
                painter: const _VinylPainter(),
              ),
            ),
            ClipOval(
              child: SizedBox.square(
                dimension: label,
                child: _Art(image: artImage, palette: palette),
              ),
            ),
            // Furo central
            Container(
              width: d * 0.03,
              height: d * 0.03,
              decoration: const BoxDecoration(
                color: Color(0xFF0B0B0B),
                shape: BoxShape.circle,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _VinylPainter extends CustomPainter {
  const _VinylPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF111111));

    // Sulcos
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    for (var rr = r * 0.22; rr < r * 0.97; rr += 5) {
      final a = 0.035 + 0.03 * ((rr / 5).floor() % 3 == 0 ? 1 : 0);
      groove.color = Colors.white.withValues(alpha: a);
      canvas.drawCircle(c, rr, groove);
    }

    // Reflexo em dois feixes opostos
    final sheen = Paint()
      ..shader = SweepGradient(
        colors: [
          Colors.transparent,
          Colors.white.withValues(alpha: 0.13),
          Colors.transparent,
          Colors.transparent,
          Colors.white.withValues(alpha: 0.10),
          Colors.transparent,
        ],
        stops: const [0.0, 0.08, 0.18, 0.5, 0.58, 0.68],
        transform: const GradientRotation(-0.6),
      ).createShader(Rect.fromCircle(center: c, radius: r));
    canvas.drawCircle(c, r * 0.97, sheen);

    // Borda
    canvas.drawCircle(
      c,
      r - 1,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white.withValues(alpha: 0.08),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _KindPill extends StatelessWidget {
  const _KindPill({required this.label, required this.accent});
  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 13),
      decoration: BoxDecoration(
        color: _ink(context).withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(100),
        border: Border.all(
          color: _ink(context).withValues(alpha: 0.16),
          width: 1.4,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: accent,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(color: accent.withValues(alpha: 0.7), blurRadius: 12),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Text(
            label,
            style: TextStyle(
              color: _ink(context),
              fontSize: 24,
              fontWeight: FontWeight.w700,
              letterSpacing: 3.6,
            ),
          ),
        ],
      ),
    );
  }
}

/// Ícone oficial do app (assets/icon/icon.png) com cantos de ícone Android.
class _AppIcon extends StatelessWidget {
  const _AppIcon({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(size * 0.26);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: size * 0.4,
            offset: Offset(0, size * 0.08),
          ),
        ],
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(
          color: _ink(context).withValues(alpha: 0.22),
          width: 1.5,
        ),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Image.asset(
          _appIconAsset,
          width: size,
          height: size,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.high,
        ),
      ),
    );
  }
}

const _appIconAsset = 'assets/icon/icon.png';

/// Assinatura do app no rodapé.
class _BrandMark extends StatelessWidget {
  const _BrandMark({this.compact = false});
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final mark = _AppIcon(size: compact ? 68 : 62);
    if (compact) return mark;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        mark,
        const SizedBox(width: 16),
        Text(
          'Constanza Músicas',
          style: TextStyle(
            color: _ink(context).withValues(alpha: 0.9),
            fontSize: 30,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.2,
          ),
        ),
      ],
    );
  }
}

/// Textura de grão — desligada. Ruído fino é o que a recompressão JPEG do
/// WhatsApp/Instagram pior trata: virava manchas e blocos em toda a imagem.
/// Fica o widget para os modelos não mudarem de estrutura.
class _Grain extends StatelessWidget {
  const _Grain();

  static const bool enabled = false;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return const SizedBox.shrink();
    return const Opacity(
      opacity: 0.05,
      child: CustomPaint(
        size: Size(ShareService._w, ShareService._h),
        painter: _GrainPainter(),
      ),
    );
  }
}

// ============================================================
// SONG / ALBUM / ARTIST / PLAYLIST POSTER — Artwork hero
// ============================================================

class _SongPoster extends StatelessWidget {
  const _SongPoster({
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.meta,
    required this.palette,
    required this.artImage,
  });

  final _PosterKind kind;
  final String title;
  final String subtitle;
  final String? meta;
  final ArtworkPalette palette;
  final ui.Image? artImage;

  // Artwork fills a 1:1 square (1080×1080) at the top of the 1080×1920 canvas.
  static const double _artH = 1080.0;
  // Content starts inside the fade zone for visual continuity.
  static const double _contentTop = 940.0;

  @override
  Widget build(BuildContext context) {
    final base = _toneBase(context, palette.dominant, max: 0.11);
    return SizedBox(
      width: ShareService._w,
      height: ShareService._h,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // ── 1. Near-black base derived from dominant ──────
          Container(color: base),

          // ── 2. Artwork edge-to-edge at the top ───────────
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: _artH,
            child: Stack(
              fit: StackFit.expand,
              children: [
                artImage != null
                    ? RawImage(
                        image: artImage!,
                        fit: BoxFit.cover,
                        filterQuality: FilterQuality.high,
                      )
                    : DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              palette.secondary ?? palette.muted,
                              palette.vibrant,
                              palette.dominant,
                            ],
                          ),
                        ),
                      ),
                // Side vignettes
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.black.withValues(alpha: 0.45),
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.45),
                      ],
                      stops: const [0.0, 0.42, 1.0],
                    ),
                  ),
                ),
                // Bottom fade — artwork dissolves into the dark base
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Colors.transparent,
                        base.withValues(alpha: 0.55),
                        base,
                      ],
                      stops: const [0.0, 0.46, 0.76, 1.0],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // ── 3. Subtle accent haze beneath artwork ─────────
          Positioned(
            top: 640,
            left: -220,
            right: -220,
            height: 640,
            child: IgnorePointer(
              child: Opacity(
                opacity: 0.28,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      colors: [palette.vibrant, Colors.transparent],
                    ),
                  ),
                ),
              ),
            ),
          ),

          // ── 4. Textura (desligada na exportação — ver _Grain) ──
          const _Grain(),

          // ── 5. Rótulo por cima da capa (antes ficava entre a capa e o
          // título, a tapar a arte). Sempre tinta clara: assenta na imagem.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 320,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.45),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: 110,
            left: 80,
            right: 80,
            child: _PosterTone(
              light: false,
              child: _TopBar(palette: palette, kind: kind),
            ),
          ),

          // ── 6. Text content — bottom section ─────────────
          Positioned(
            top: _contentTop,
            left: 80,
            right: 80,
            bottom: 80,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _TitleBlock(
                      title: title,
                      subtitle: subtitle,
                      meta: meta,
                      palette: palette,
                    ),
                  ],
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      height: 1.5,
                      color: _ink(context).withValues(alpha: 0.12),
                    ),
                    const SizedBox(height: 44),
                    const Center(child: _Branding()),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// LYRICS POSTER — compact header + lyrics as hero
// ============================================================

typedef _LyricsWindow = ({List<LyricLine> lines, int highlight});

/// Capa pequena com cantos arredondados (cabeçalhos dos posters de letra).
class _ArtThumb extends StatelessWidget {
  const _ArtThumb({
    required this.image,
    required this.palette,
    required this.size,
  });
  final ui.Image? image;
  final ArtworkPalette palette;
  final double size;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(size * 0.18);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 30,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: _Art(image: image, palette: palette),
      ),
    );
  }
}

// ============================================================
// LETRA "CARTÃO" — cartão de cor sólida, letra em destaque
// ============================================================

class _LyricsCardPoster extends StatelessWidget {
  const _LyricsCardPoster({
    required this.title,
    required this.subtitle,
    required this.palette,
    required this.artImage,
    required this.window,
  });

  final String title;
  final String subtitle;
  final ArtworkPalette palette;
  final ui.Image? artImage;
  final _LyricsWindow window;

  @override
  Widget build(BuildContext context) {
    // Cor do cartão: tom da capa. No tom escuro fica escuro o bastante para
    // texto branco; no claro fica pastel para a tinta grafite — senão a letra
    // escura assentava num cartão escuro e quase desaparecia.
    final light = _PosterTone.isLight(context);
    final hsl = HSLColor.fromColor(palette.vibrant);
    final card = light
        ? hsl
              .withLightness(0.86)
              .withSaturation(hsl.saturation.clamp(0.30, 0.70))
              .toColor()
        : hsl
              .withLightness(hsl.lightness.clamp(0.26, 0.34))
              .withSaturation(hsl.saturation.clamp(0.30, 0.75))
              .toColor();
    final deep = HSLColor.fromColor(
      card,
    ).withLightness(light ? 0.76 : 0.14).toColor();
    final n = window.lines.length;
    // Tradução: cor de destaque que se lê sobre o cartão (claro ou escuro).
    final trAccent = light
        ? HSLColor.fromColor(palette.vibrant).withLightness(0.32).toColor()
        : _readableAccent(palette.vibrant);
    // Menos linhas → letra maior.
    final longest = window.lines.fold<int>(
      0,
      (m, l) => l.text.length > m ? l.text.length : m,
    );
    var fontSize = n <= 2 ? 104.0 : (n <= 4 ? 88.0 : 78.0);
    // Versos compridos quebram em várias linhas: encolhe um pouco.
    if (longest > 34) fontSize *= 0.88;

    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [card, deep],
            ),
          ),
        ),
        Positioned(
          top: -300,
          left: -300,
          width: 1100,
          height: 1100,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  _ink(context).withValues(alpha: 0.14),
                  _ink(context).withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
        ),
        const _Grain(),

        // Cabeçalho
        Positioned(
          top: 150,
          left: 96,
          right: 96,
          child: Row(
            children: [
              _ArtThumb(image: artImage, palette: palette, size: 160),
              const SizedBox(width: 36),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _ink(context),
                        fontSize: 44,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1.0,
                        height: 1.08,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _ink(context).withValues(alpha: 0.72),
                        fontSize: 32,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // Letra
        Positioned(
          top: 360,
          bottom: 250,
          left: 96,
          right: 96,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < n; i++)
                Padding(
                  padding: EdgeInsets.only(bottom: i < n - 1 ? 34 : 0),
                  child: Text.rich(
                    _lyricSpan(
                      window.lines[i].text,
                      TextStyle(
                        // Contraste claro entre o verso destacado e os outros.
                        color: _ink(
                          context,
                        ).withValues(alpha: i == window.highlight ? 1.0 : 0.5),
                        fontSize: fontSize,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1.4,
                        height: 1.18,
                      ),
                      trAccent,
                    ),
                    maxLines: 5,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        ),

        // Rodapé
        Positioned(
          left: 96,
          right: 96,
          bottom: 110,
          child: Row(
            children: [
              const _BrandMark(),
              const Spacer(),
              Icon(
                Icons.format_quote_rounded,
                size: 56,
                color: _ink(context).withValues(alpha: 0.35),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ============================================================
// LETRA "CITAÇÃO" — o verso atual como frase em destaque
// ============================================================

class _LyricsQuotePoster extends StatelessWidget {
  const _LyricsQuotePoster({
    required this.title,
    required this.subtitle,
    required this.palette,
    required this.artImage,
    required this.window,
  });

  final String title;
  final String subtitle;
  final ArtworkPalette palette;
  final ui.Image? artImage;
  final _LyricsWindow window;

  @override
  Widget build(BuildContext context) {
    final base = _toneBase(context, palette.dominant);
    final accent = _readableAccent(palette.vibrant);
    final quote = window.lines.map((l) => l.text.trim()).join('\n');
    final quoteSize = quote.length <= 40
        ? 112.0
        : quote.length <= 80
        ? 94.0
        : 76.0;
    final qStyle = TextStyle(
      color: _ink(context),
      fontSize: quoteSize,
      fontWeight: FontWeight.w800,
      letterSpacing: -quoteSize * 0.026,
      height: 1.1,
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        Container(color: base),
        if (artImage != null)
          Opacity(
            opacity: 0.55,
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(
                sigmaX: 120,
                sigmaY: 120,
                tileMode: TileMode.clamp,
              ),
              child: Transform.scale(
                scale: 1.5,
                child: RawImage(image: artImage, fit: BoxFit.cover),
              ),
            ),
          ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                base.withValues(alpha: 0.55),
                base.withValues(alpha: 0.80),
                base,
              ],
              stops: const [0.0, 0.6, 1.0],
            ),
          ),
        ),
        const _Grain(),

        Positioned(
          top: 120,
          left: 96,
          right: 96,
          child: Row(
            children: [
              _KindPill(label: 'LETRA', accent: accent),
              const Spacer(),
              const _BrandMark(compact: true),
            ],
          ),
        ),

        // Aspas + verso + créditos num só bloco, centrado na altura livre:
        // antes o verso ficava em cima e os créditos no fundo, com um vazio
        // enorme entre os dois.
        Positioned(
          top: 240,
          left: 96,
          right: 96,
          bottom: 190,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // O glifo tem muito ar em cima; recorta só a parte visível.
              SizedBox(
                height: 150,
                child: OverflowBox(
                  alignment: Alignment.topLeft,
                  maxHeight: 440,
                  child: Transform.translate(
                    offset: const Offset(-10, -46),
                    child: Text(
                      '“',
                      style: TextStyle(
                        color: accent,
                        fontSize: 340,
                        fontWeight: FontWeight.w900,
                        height: 1.0,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Flexible(
                child: Text.rich(
                  TextSpan(
                    children: [
                      for (var i = 0; i < window.lines.length; i++) ...[
                        if (i > 0) const TextSpan(text: '\n'),
                        _lyricSpan(window.lines[i].text.trim(), qStyle, accent),
                      ],
                    ],
                  ),
                  maxLines: 9,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 110),
              Row(
                children: [
                  _ArtThumb(image: artImage, palette: palette, size: 150),
                  const SizedBox(width: 36),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _ink(context),
                            fontSize: 46,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1.0,
                            height: 1.08,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _toneAccent(context, palette.vibrant),
                            fontSize: 34,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        Positioned(
          left: 96,
          right: 96,
          bottom: 150,
          child: Container(
            height: 1.5,
            color: _ink(context).withValues(alpha: 0.14),
          ),
        ),
        Positioned(
          left: 96,
          bottom: 84,
          child: Text(
            'CONSTANZA MÚSICAS',
            style: TextStyle(
              color: _ink(context).withValues(alpha: 0.6),
              fontSize: 24,
              fontWeight: FontWeight.w700,
              letterSpacing: 5,
            ),
          ),
        ),
      ],
    );
  }
}

/// Brilho circular de cor num canto do poster.
class _Blob extends StatelessWidget {
  const _Blob({this.right, this.top, required this.size, required this.color});
  final double? right, top;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      right: right,
      top: top,
      child: IgnorePointer(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [color, color.withValues(alpha: 0)],
              stops: const [0.0, 1.0],
            ),
          ),
        ),
      ),
    );
  }
}

/// Grain leve — dois círculos por “tile” pseudo-aleatório.
class _GrainPainter extends CustomPainter {
  const _GrainPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xFFFFFFFF);
    // Pseudo-random determinístico — sem dependência externa.
    var seed = 1469598103;
    int next() {
      seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF;
      return seed;
    }

    const count = 1800;
    for (var i = 0; i < count; i++) {
      final x = (next() % size.width.toInt()).toDouble();
      final y = (next() % size.height.toInt()).toDouble();
      canvas.drawCircle(Offset(x, y), 0.6, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ============================================================
// SUBCOMPONENTES — barra superior, título, branding, waveform
// ============================================================

class _TopBar extends StatelessWidget {
  const _TopBar({required this.palette, required this.kind});
  final ArtworkPalette palette;
  final _PosterKind kind;

  @override
  Widget build(BuildContext context) {
    final (label, icon) = switch (kind) {
      _PosterKind.song => ('A OUVIR AGORA', Icons.graphic_eq_rounded),
      _PosterKind.album => ('ÁLBUM', Icons.album_rounded),
      _PosterKind.artist => ('ARTISTA', Icons.person_rounded),
      _PosterKind.playlist => ('PLAYLIST', Icons.queue_music_rounded),
      _PosterKind.lyrics => ('LETRA', Icons.lyrics_rounded),
    };
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
          decoration: BoxDecoration(
            color: _ink(context).withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(100),
            border: Border.all(
              color: _ink(context).withValues(alpha: 0.16),
              width: 1.2,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: palette.vibrant, size: 22),
              const SizedBox(width: 10),
              Text(
                label,
                style: TextStyle(
                  color: _ink(context),
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 3,
                ),
              ),
            ],
          ),
        ),
        const _AppIcon(size: 60),
      ],
    );
  }
}

class _TitleBlock extends StatelessWidget {
  const _TitleBlock({
    required this.title,
    required this.subtitle,
    required this.meta,
    required this.palette,
  });

  final String title;
  final String subtitle;
  final String? meta;
  final ArtworkPalette palette;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Marca colorida acima do título — assinatura editorial.
        Container(
          width: 56,
          height: 4,
          decoration: BoxDecoration(
            color: palette.vibrant,
            borderRadius: BorderRadius.circular(4),
            boxShadow: [
              BoxShadow(
                color: palette.vibrant.withValues(alpha: 0.6),
                blurRadius: 12,
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
        Text(
          title,
          textAlign: TextAlign.left,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: _ink(context),
            fontSize: 104,
            fontWeight: FontWeight.w800,
            letterSpacing: -2.8,
            height: 1.0,
            // Sombra só no escuro: no claro deixava o título 'sujo'.
            shadows: _PosterTone.isLight(context)
                ? null
                : [
                    Shadow(
                      color: Colors.black.withValues(alpha: 0.4),
                      blurRadius: 22,
                      offset: const Offset(0, 4),
                    ),
                  ],
          ),
        ),
        const SizedBox(height: 20),
        Text(
          subtitle,
          textAlign: TextAlign.left,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: _ink(context).withValues(alpha: 0.88),
            fontSize: 44,
            fontWeight: FontWeight.w500,
            letterSpacing: -0.4,
          ),
        ),
        if (meta != null && meta!.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            meta!,
            textAlign: TextAlign.left,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: _ink(context).withValues(alpha: 0.6),
              fontSize: 30,
              fontWeight: FontWeight.w500,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ],
    );
  }
}

class _Branding extends StatelessWidget {
  const _Branding();

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const _AppIcon(size: 58),
            const SizedBox(width: 14),
            Text(
              'Constanza Músicas',
              style: TextStyle(
                color: _ink(context).withValues(alpha: 0.92),
                fontSize: 30,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Sua música. Seu silêncio. Seu momento.',
          style: TextStyle(
            color: _ink(context).withValues(alpha: 0.55),
            fontSize: 22,
            fontStyle: FontStyle.italic,
            letterSpacing: 0.3,
          ),
        ),
      ],
    );
  }
}

// ============================================================
// RETROSPETIVA DO MÊS — resumo, artista do mês e frase mais ouvida
// ============================================================

/// "42" + "h 10 min" / "35" + "min" — número grande dos posters.
({String value, String unit}) _recapTime(Duration d) {
  if (d.inHours >= 1) {
    final m = d.inMinutes.remainder(60);
    return (value: '${d.inHours}', unit: m > 0 ? 'h $m min' : 'horas');
  }
  return (value: '${d.inMinutes}', unit: 'min');
}

/// Fundo comum: tom da capa, arte muito desfocada e grão.
class _RecapBackground extends StatelessWidget {
  const _RecapBackground({required this.palette, required this.artImage});
  final ArtworkPalette palette;
  final ui.Image? artImage;

  @override
  Widget build(BuildContext context) {
    final base = _toneBase(context, palette.dominant);
    return Stack(
      fit: StackFit.expand,
      children: [
        Container(color: base),
        if (artImage != null)
          Opacity(
            opacity: 0.5,
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(
                sigmaX: 120,
                sigmaY: 120,
                tileMode: TileMode.clamp,
              ),
              child: Transform.scale(
                scale: 1.5,
                child: RawImage(image: artImage, fit: BoxFit.cover),
              ),
            ),
          ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                base.withValues(alpha: 0.45),
                base.withValues(alpha: 0.82),
                base,
              ],
              stops: const [0.0, 0.55, 1.0],
            ),
          ),
        ),
        _Blob(
          right: -300,
          top: -240,
          size: 820,
          color: palette.vibrant.withValues(alpha: 0.22),
        ),
        const _Grain(),
      ],
    );
  }
}

/// Cabeçalho (pílula, mês) e rodapé com a assinatura do app; [child] ocupa o meio.
class _RecapFrame extends StatelessWidget {
  const _RecapFrame({
    required this.monthLabel,
    required this.accent,
    required this.child,
    this.pill = 'RETROSPETIVA',
  });
  final String monthLabel;
  final Color accent;
  final Widget child;
  final String pill;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          top: 120,
          left: 96,
          right: 96,
          child: Row(
            children: [
              _KindPill(label: pill, accent: accent),
              const Spacer(),
              const _BrandMark(compact: true),
            ],
          ),
        ),
        Positioned(
          top: 250,
          left: 96,
          right: 96,
          child: Text(
            monthLabel.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: _ink(context).withValues(alpha: 0.6),
              fontSize: 30,
              fontWeight: FontWeight.w700,
              letterSpacing: 6,
            ),
          ),
        ),
        Positioned(top: 340, left: 96, right: 96, bottom: 230, child: child),
        Positioned(
          left: 96,
          right: 96,
          bottom: 170,
          child: Container(
            height: 1.5,
            color: _ink(context).withValues(alpha: 0.12),
          ),
        ),
        Positioned(
          left: 96,
          bottom: 100,
          child: Text(
            'CONSTANZA MÚSICAS',
            style: TextStyle(
              color: _ink(context).withValues(alpha: 0.55),
              fontSize: 20,
              fontWeight: FontWeight.w700,
              letterSpacing: 4,
            ),
          ),
        ),
      ],
    );
  }
}

/// Rótulo pequeno em maiúsculas dos posters da Retrospetiva.
class _RecapLabel extends StatelessWidget {
  const _RecapLabel(this.text, {required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      color: color,
      fontSize: 24,
      fontWeight: FontWeight.w800,
      letterSpacing: 4,
    ),
  );
}

/// Poster de lista: nome da playlist em grande e as músicas numeradas.
class _TrackListPoster extends StatelessWidget {
  const _TrackListPoster({
    required this.title,
    required this.subtitle,
    required this.tracks,
    required this.palette,
    required this.artImage,
  });
  final String title;
  final String subtitle;
  final List<Song> tracks;
  final ArtworkPalette palette;
  final ui.Image? artImage;

  static const _shown = 8;

  @override
  Widget build(BuildContext context) {
    final accent = _toneAccent(context, palette.vibrant);
    final ink = _ink(context);
    final top = tracks.take(_shown).toList();
    final extra = tracks.length - top.length;

    return Stack(
      fit: StackFit.expand,
      children: [
        _RecapBackground(palette: palette, artImage: artImage),
        _RecapFrame(
          monthLabel: subtitle,
          accent: accent,
          pill: 'PLAYLIST',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: ink,
                  fontSize: 104,
                  height: 1.0,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -4,
                ),
              ),
              const SizedBox(height: 70),
              for (var i = 0; i < top.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 26),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 84,
                        child: Text(
                          '${i + 1}'.padLeft(2, '0'),
                          style: TextStyle(
                            color: i == 0 ? accent : ink.withValues(alpha: 0.4),
                            fontSize: 40,
                            fontWeight: FontWeight.w900,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              top[i].title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: ink,
                                fontSize: 38,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.6,
                              ),
                            ),
                            Text(
                              top[i].artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: ink.withValues(alpha: 0.6),
                                fontSize: 26,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              if (extra > 0)
                Padding(
                  padding: const EdgeInsets.only(left: 84),
                  child: Text(
                    '+ $extra ${extra == 1 ? "música" : "músicas"}',
                    style: TextStyle(
                      color: ink.withValues(alpha: 0.5),
                      fontSize: 28,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RecapSummaryPoster extends StatelessWidget {
  const _RecapSummaryPoster({
    required this.recap,
    required this.monthLabel,
    required this.palette,
    required this.artImage,
  });
  final MonthRecap recap;
  final String monthLabel;
  final ArtworkPalette palette;
  final ui.Image? artImage;

  @override
  Widget build(BuildContext context) {
    final accent = _toneAccent(context, palette.vibrant);
    final ink = _ink(context);
    final time = _recapTime(recap.totalListened);
    final top = recap.songs.take(5).toList();

    return Stack(
      fit: StackFit.expand,
      children: [
        _RecapBackground(palette: palette, artImage: artImage),
        _RecapFrame(
          monthLabel: monthLabel,
          accent: accent,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    time.value,
                    style: TextStyle(
                      color: ink,
                      fontSize: 230,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -10,
                      height: 1.0,
                    ),
                  ),
                  const SizedBox(width: 24),
                  Flexible(
                    child: Text(
                      time.unit,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: accent,
                        fontSize: 54,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1,
                      ),
                    ),
                  ),
                ],
              ),
              Text(
                'de música  ·  ${recap.totalPlays} reproduções',
                style: TextStyle(
                  color: ink.withValues(alpha: 0.7),
                  fontSize: 34,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 90),
              _RecapLabel('MAIS OUVIDAS', color: ink.withValues(alpha: 0.55)),
              const SizedBox(height: 28),
              for (var i = 0; i < top.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 30),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 84,
                        child: Text(
                          '${i + 1}',
                          style: TextStyle(
                            color: i == 0 ? accent : ink.withValues(alpha: 0.4),
                            fontSize: 56,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -2,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              top[i].title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: ink,
                                fontSize: 40,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.8,
                              ),
                            ),
                            Text(
                              top[i].artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: ink.withValues(alpha: 0.6),
                                fontSize: 28,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 20),
                      Text(
                        '${top[i].plays}×',
                        style: TextStyle(
                          color: ink.withValues(alpha: 0.55),
                          fontSize: 30,
                          fontWeight: FontWeight.w700,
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

class _RecapArtistPoster extends StatelessWidget {
  const _RecapArtistPoster({
    required this.recap,
    required this.monthLabel,
    required this.palette,
    required this.artImage,
  });
  final MonthRecap recap;
  final String monthLabel;
  final ArtworkPalette palette;
  final ui.Image? artImage;

  @override
  Widget build(BuildContext context) {
    final accent = _toneAccent(context, palette.vibrant);
    final ink = _ink(context);
    final artist = recap.artists.first;
    final time = _recapTime(artist.listened);
    final others = recap.artists.skip(1).take(4).toList();

    return Stack(
      fit: StackFit.expand,
      children: [
        _RecapBackground(palette: palette, artImage: artImage),
        _RecapFrame(
          monthLabel: monthLabel,
          accent: accent,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ArtThumb(image: artImage, palette: palette, size: 500),
              const SizedBox(height: 56),
              _RecapLabel('O ARTISTA DO MÊS', color: accent),
              const SizedBox(height: 16),
              Text(
                artist.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: ink,
                  fontSize: 96,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -3,
                  height: 1.0,
                ),
              ),
              const SizedBox(height: 20),
              Text(
                '${time.value} ${time.unit}  ·  ${artist.plays} reproduções',
                style: TextStyle(
                  color: ink.withValues(alpha: 0.7),
                  fontSize: 34,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const Spacer(),
              if (others.isNotEmpty) ...[
                _RecapLabel('A SEGUIR', color: ink.withValues(alpha: 0.5)),
                const SizedBox(height: 18),
                Text(
                  [
                    for (var i = 0; i < others.length; i++)
                      '${i + 2}. ${others[i].name}',
                  ].join('\n'),
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ink.withValues(alpha: 0.85),
                    fontSize: 36,
                    fontWeight: FontWeight.w700,
                    height: 1.45,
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

class _RecapLinePoster extends StatelessWidget {
  const _RecapLinePoster({
    required this.line,
    required this.monthLabel,
    required this.palette,
    required this.artImage,
  });
  final RecapLine line;
  final String monthLabel;
  final ArtworkPalette palette;
  final ui.Image? artImage;

  @override
  Widget build(BuildContext context) {
    final accent = _toneAccent(context, palette.vibrant);
    final ink = _ink(context);
    final long = line.text.length > 70;

    return Stack(
      fit: StackFit.expand,
      children: [
        _RecapBackground(palette: palette, artImage: artImage),
        _RecapFrame(
          monthLabel: monthLabel,
          accent: accent,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _RecapLabel('A FRASE QUE MAIS OUVISTE', color: accent),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '“${line.text}”',
                    maxLines: 7,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: ink,
                      fontSize: long ? 76 : 98,
                      fontWeight: FontWeight.w800,
                      letterSpacing: long ? -1.6 : -2.6,
                      height: 1.12,
                    ),
                  ),
                ),
              ),
              Text(
                'Ouvida ${line.times} ${line.times == 1 ? "vez" : "vezes"} este mês',
                style: TextStyle(
                  color: ink.withValues(alpha: 0.7),
                  fontSize: 32,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 44),
              Row(
                children: [
                  _ArtThumb(image: artImage, palette: palette, size: 140),
                  const SizedBox(width: 32),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          line.song.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: ink,
                            fontSize: 42,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1,
                            height: 1.08,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          line.song.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: ink.withValues(alpha: 0.7),
                            fontSize: 30,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
