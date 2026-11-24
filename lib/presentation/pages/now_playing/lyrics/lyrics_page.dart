// ignore_for_file: use_build_context_synchronously, curly_braces_in_flow_control_structures, unused_element_parameter
part of '../now_playing_page.dart';

class _LyricsPage extends ConsumerStatefulWidget {
  const _LyricsPage({required this.song});
  final Song song;

  @override
  ConsumerState<_LyricsPage> createState() => _LyricsPageState();
}

class _LyricsPageState extends ConsumerState<_LyricsPage>
    with SingleTickerProviderStateMixin {
  final ScrollController _scroll = ScrollController();

  // ── Relógio da letra ────────────────────────────────────────
  // Posição estimada a 60 fps (ver PlaybackClock). A página só faz setState
  // quando a LINHA muda; karaoke, pulso e pausas ouvem o relógio direto.
  late final PlaybackClock _clock;
  int _curIdx = -1;
  final Map<int, GlobalKey> _lineKeys = {};
  int _lastScrolledIndex = -1;
  int _scrollAttempt = 0;
  bool _scrollScheduled = false;
  bool _userIsScrolling = false;
  Timer? _userScrollTimer;
  static const _scrollCooldown = Duration(seconds: 3);

  bool _isSearching = false;

  /// Música para a qual já se disparou a busca automática nesta sessão de
  /// tela — evita repetir a chamada a cada rebuild.
  String? _autoSearchedSongId;

  /// Tamanho da fonte (3 níveis)
  double _baseFontSize = 22.0;
  static const _fontSizes = [18.0, 22.0, 28.0];
  int _fontIdx = 1;

  String _fontLabel(AppLocalizations l10n, int idx) {
    switch (idx) {
      case 0:
        return l10n.lyricsFontSmall;
      case 2:
        return l10n.lyricsFontLarge;
      default:
        return l10n.lyricsFontMedium;
    }
  }

  GlobalKey _keyFor(int idx) => _lineKeys.putIfAbsent(idx, () => GlobalKey());

  // ── Tradução do utilizador ─────────────────────────────────
  TranslationMode _trMode = LyricsTranslationService.loadMode();

  /// Cache do alinhamento: só recalcula quando muda a música, a letra
  /// (outra lista) ou a tradução guardada (_trRev). O build corre a cada
  /// troca de linha e o alinhamento lê/decodifica JSON.
  (String, List<LyricLine>, int)? _trKey;
  List<String?>? _trAligned;
  int _trRev = 0;

  List<String?>? _translationsFor(String songId, List<LyricLine> lines) {
    final key = (songId, lines, _trRev);
    final old = _trKey;
    if (old != null &&
        old.$1 == key.$1 &&
        identical(old.$2, key.$2) &&
        old.$3 == key.$3) {
      return _trAligned;
    }
    _trKey = key;
    final t = LyricsTranslationService.load(songId);
    _trAligned = t?.alignTo([for (final l in lines) l.text]);
    return _trAligned;
  }

  Future<void> _openTranslationEditor(Song song, List<LyricLine> lines) async {
    final changed = await openTranslationEditor(
      context,
      songId: song.id,
      title: song.title,
      artist: song.artist,
      original: [for (final l in lines) l.text],
    );
    if (!changed || !mounted) return;
    setState(() {
      _trRev++;
      // Acabou de traduzir: mostra logo a tradução.
      if (_trMode == TranslationMode.off) _trMode = TranslationMode.both;
    });
    await LyricsTranslationService.saveMode(_trMode);
  }

  /// Botão 文A: sem tradução abre o editor; com tradução alterna
  /// original + tradução → só tradução → só original.
  Future<void> _onTranslatePressed(Song song, List<LyricLine> lines) async {
    if (_translationsFor(song.id, lines) == null) {
      return _openTranslationEditor(song, lines);
    }
    final next = TranslationMode
        .values[(_trMode.index + 1) % TranslationMode.values.length];
    HapticFeedback.selectionClick();
    setState(() => _trMode = next);
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(milliseconds: 1400),
          content: Text(switch (next) {
            TranslationMode.both => l10n.lyricsTranslationModeBoth,
            TranslationMode.only => l10n.lyricsTranslationModeOnly,
            TranslationMode.off => l10n.lyricsTranslationModeOff,
          }),
        ),
      );
    await LyricsTranslationService.saveMode(next);
  }

  @override
  void initState() {
    super.initState();
    final player = ref.read(playerProvider);
    _clock = PlaybackClock(this, initial: player.position)
      ..playing = player.isPlaying
      ..speed = ref.read(audioSettingsProvider).playbackSpeed
      ..addListener(_onClock);
    ref.listenManual(playerProvider.select((s) => s.position), (_, pos) {
      _clock.report(pos);
    });
    ref.listenManual(playerProvider.select((s) => s.isPlaying), (_, playing) {
      _clock.playing = playing;
    });
    ref.listenManual(audioSettingsProvider.select((s) => s.playbackSpeed), (
      _,
      v,
    ) {
      _clock.speed = v;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(lyricsProvider.notifier).loadForSong(widget.song.id);
    });
  }

  void _onClock() {
    final idx = ref.read(lyricsProvider).currentLineIndex(_clock.value);
    if (idx != _curIdx && mounted) setState(() => _curIdx = idx);
    // Retoma o foco depois de o utilizador mexer na letra: verificado a cada
    // frame em vez de depender de uma notificação de "fim de scroll" (que
    // nem sempre chega — p. ex. ao puxar para lá do topo).
    if (_userIsScrolling &&
        !_dragging &&
        DateTime.now().difference(_lastUserScrollAt) > _scrollCooldown) {
      _resumeAutoScroll();
    }
  }

  bool _dragging = false;
  DateTime _lastUserScrollAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void dispose() {
    _clock.dispose();
    _userScrollTimer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  // ── Scroll inteligente ──────────────────────────────────────

  void _onUserScrollStart() {
    _dragging = true;
    _lastUserScrollAt = DateTime.now();
    if (!_userIsScrolling) setState(() => _userIsScrolling = true);
  }

  void _onUserScrollEnd() {
    _dragging = false;
    _lastUserScrollAt = DateTime.now();
  }

  void _resumeAutoScroll() {
    _userScrollTimer?.cancel();
    _dragging = false;
    setState(() {
      _userIsScrolling = false;
      _lastScrolledIndex = -1;
      _scrollAttempt = 0;
      // Qualquer agendamento antigo fica sem efeito: força um novo.
      _scrollScheduled = false;
    });
    // Centra já, sem esperar que a linha mude.
    if (_curIdx >= 0) _armScroll(_curIdx);
  }

  /// Agenda uma centralização da linha [idx] para depois do frame atual.
  /// Garante uma única cadeia de scroll ativa — evita "tempestade" de
  /// callbacks, já que o build dispara a cada tick de posição da música.
  void _scheduleScroll(int idx) {
    if (idx < 0 ||
        _userIsScrolling ||
        idx == _lastScrolledIndex ||
        _scrollScheduled) {
      return;
    }
    _armScroll(idx);
  }

  void _armScroll(int idx) {
    _scrollScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollScheduled = false;
      if (mounted) _scrollToLine(idx);
    });
  }

  void _scrollToLine(int idx) {
    if (idx < 0 || _userIsScrolling || !mounted) return;
    if (idx == _lastScrolledIndex) return;

    final ctx = _lineKeys[idx]?.currentContext;
    if (ctx != null) {
      // Linha já renderizada — centra com precisão. alignment 0.5 ignora a
      // altura variável da linha (fontes maiores ou texto que quebra).
      _lastScrolledIndex = idx;
      _scrollAttempt = 0;
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 600),
        curve: Curves.easeOutCubic,
        alignment: 0.5,
      );
      return;
    }

    // Linha-alvo fora da área renderizada — acontece ao abrir/reabrir a tela
    // com a música já a meio: o ListView só constrói os itens visíveis, então
    // a GlobalKey ainda não tem context. Aproximamo-nos com saltos instantâneos
    // até a linha existir e, no frame seguinte, centramos suavemente.
    if (!_scroll.hasClients || _scrollAttempt >= 40) {
      _scrollAttempt = 0;
      return;
    }
    _scrollAttempt++;
    final pos = _scroll.position;
    final vp = pos.viewportDimension;
    final built = _lineKeys.entries
        .where((e) => e.value.currentContext != null)
        .map((e) => e.key)
        .toList();
    double target;
    if (built.isNotEmpty && built.every((i) => i < idx)) {
      target = pos.pixels + vp * 0.85; // alvo está abaixo
    } else if (built.isNotEmpty && built.every((i) => i > idx)) {
      target = pos.pixels - vp * 0.85; // alvo está acima
    } else {
      target = idx * 64.0; // direção indefinida — estimativa por índice
    }
    _scroll.jumpTo(target.clamp(pos.minScrollExtent, pos.maxScrollExtent));
    _armScroll(idx);
  }

  void _cycleFontSize() {
    setState(() {
      _fontIdx = (_fontIdx + 1) % _fontSizes.length;
      _baseFontSize = _fontSizes[_fontIdx];
      _lastScrolledIndex = -1;
    });
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.lyricsFontSizeApplied(_fontLabel(l10n, _fontIdx))),
        duration: const Duration(milliseconds: 800),
      ),
    );
  }

  void _seekToLine(Duration? ts) {
    if (ts == null) return;
    // Toca a linha no momento em que ela acende (respeita o ajuste).
    final offset = ref.read(lyricsProvider).offsetMs;
    final target = ts - Duration(milliseconds: offset);
    final pos = target.isNegative ? Duration.zero : target;
    ref.read(playerProvider.notifier).seek(pos);
    _clock.jump(pos);
    _resumeAutoScroll();
  }

  void _copyLyrics(ColorScheme c) {
    final l10n = AppLocalizations.of(context);
    final text = ref.read(lyricsProvider).lines.map((l) => l.text).join('\n');
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.lyricsCopied),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // ── Busca online ────────────────────────────────────────────

  /// Id da faixa tocando agora (fallback para a que abriu a tela). Usado pelos
  /// guards de corrida das buscas online.
  String _currentSongId() =>
      ref.read(playerProvider).currentSong?.id ?? widget.song.id;

  Future<void> _searchOnline({bool auto = false}) async {
    if (_isSearching) return;
    setState(() => _isSearching = true);
    // Sempre usar a música atual do player — não a que abriu a tela. Capturada
    // ANTES do try para que o guard de corrida (e o catch) saibam qual faixa
    // originou esta busca, mesmo que o utilizador pule de música durante o await.
    final song = ref.read(playerProvider).currentSong ?? widget.song;
    final targetId = song.id;
    try {
      // Garante que o lyricsProvider está vinculado a esta música antes de
      // qualquer escrita (evita salvar letras na chave errada).
      await ref.read(lyricsProvider.notifier).loadForSong(targetId);
      final lines = await LyricsFetchService.fetch(
        title: song.title,
        artist: song.artist,
        album: song.album,
        duration: song.duration,
      );
      if (!mounted) return;

      // A faixa ainda é a que originou a busca? Se o utilizador pulou durante
      // o await, o resultado é persistido na chave certa (targetId) mas NÃO é
      // mostrado por cima da faixa nova.
      final stillCurrent = _currentSongId() == targetId;
      final notifier = ref.read(lyricsProvider.notifier);

      if (lines != null && lines.isNotEmpty) {
        await notifier.applyOnlineResult(targetId, lines);
        if (stillCurrent && mounted) {
          final l10n = AppLocalizations.of(context);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.lyricsLinesFound(lines.length)),
              duration: const Duration(seconds: 2),
            ),
          );
        }
      } else {
        // Busca esgotada sem resultado — estado definitivo e persistido.
        // O _EmptyLyrics passa a mostrar "Nenhuma letra encontrada" com
        // botão de re-tentar, em vez de um snackbar ambíguo.
        await notifier.markOnlineMissFor(targetId);
        if (stillCurrent && mounted && !auto) {
          final l10n = AppLocalizations.of(context);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.lyricsNoneOnline),
              duration: const Duration(seconds: 2),
            ),
          );
        }
      }
    } on LyricsNetworkException {
      // Falha de rede — NÃO marcar "sem letra". A próxima tentativa (ao reabrir
      // ou tocar de novo) volta a buscar automaticamente. Silencioso no auto e
      // se o utilizador já trocou de faixa.
      if (mounted && !auto && _currentSongId() == targetId) {
        final l10n = AppLocalizations.of(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.lyricsSearchError('sem conexão')),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        final l10n = AppLocalizations.of(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.lyricsSearchError(e.toString())),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSearching = false);
    }
  }

  // ── Build ───────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final baseTheme = Theme.of(context);
    final baseColors = baseTheme.colorScheme;
    final style = ref.watch(lyricsStyleProvider);
    final palette = ref.watch(artworkPaletteProvider);
    // Chão escolhido em Estilo das letras → Cor do fundo (null = capa + véu).
    final ground = lyricsGroundColors(
      ground: style.ground,
      preset: style.groundPreset,
      customA: style.groundA,
      customB: style.groundB,
      palette: palette,
    );
    // Os chãos em gradiente são escuros: a página passa a esquema escuro
    // para o texto e os ícones continuarem legíveis no tema claro.
    final colors = ground == null ? baseColors : lyricsDarkScheme(baseColors);
    final theme = ground == null
        ? baseTheme
        : baseTheme.copyWith(
            brightness: Brightness.dark,
            colorScheme: colors,
            // O textTheme do tema claro traz cores escuras "cozidas".
            textTheme: baseTheme.textTheme.apply(
              bodyColor: colors.onSurface,
              displayColor: colors.onSurface,
            ),
            iconTheme: baseTheme.iconTheme.copyWith(color: colors.onSurface),
            appBarTheme: baseTheme.appBarTheme.copyWith(
              foregroundColor: colors.onSurface,
              iconTheme: IconThemeData(color: colors.onSurface),
              systemOverlayStyle: SystemUiOverlayStyle.light,
            ),
          );
    final lyrics = ref.watch(lyricsProvider);
    final focusColor = style.resolveFocus(colors, artwork: palette?.vibrant);
    // Energia real da faixa para o movimento Pulso (null = sem análise).
    final waveform =
        (style.motion == LyricsMotion.pulse ||
            style.backdrop != LyricsBackdrop.none)
        ? ref.watch(
            waveformProvider(
              ref.watch(playerProvider.select((s) => s.currentSong?.uri)) ?? '',
            ),
          )
        : null;
    // Recalcula já (sem esperar o próximo tick) — muda com letra/ajuste novos.
    final curIdx = lyrics.currentLineIndex(_clock.value);
    _curIdx = curIdx;
    final isLandscape =
        MediaQuery.of(context).orientation == Orientation.landscape;

    // Song atual do player — se mudar (skip no mini player), recarrega letras.
    final currentSong =
        ref.watch(playerProvider.select((s) => s.currentSong)) ?? widget.song;
    final songId = currentSong.numericId;

    ref.listen<String?>(playerProvider.select((s) => s.currentSong?.id), (
      prev,
      next,
    ) {
      if (next != null && next != prev) {
        _lineKeys.clear();
        _lastScrolledIndex = -1;
        _scrollAttempt = 0;
        _scrollScheduled = false;
        _userScrollTimer?.cancel();
        _userIsScrolling = false;
        _autoSearchedSongId = null;
        ref.read(lyricsProvider.notifier).loadForSong(next);
      }
    });

    // Busca automática ao abrir letras vazias: sem letra local e ainda
    // sem confirmação de que não existe online. Resolve o "clicar duas
    // vezes" — o utilizador já vê o resultado sem nenhuma ação.
    if (lyrics.isLoaded &&
        lyrics.isEmpty &&
        !lyrics.isEditing &&
        !lyrics.onlineMiss &&
        !_isSearching &&
        _autoSearchedSongId != currentSong.id) {
      _autoSearchedSongId = currentSong.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchOnline(auto: true);
      });
    }

    // Auto-scroll no view mode — centraliza a linha cantada em tempo real,
    // inclusive ao abrir/reabrir a tela com a música já em andamento.
    if (!lyrics.isEditing && curIdx >= 0) {
      _scheduleScroll(curIdx);
    }

    final Widget bodyContent = !lyrics.isLoaded
        ? const Center(child: CircularProgressIndicator())
        : lyrics.isEmpty && !lyrics.isEditing
        ? _EmptyLyrics(
            onAdd: () => ref.read(lyricsProvider.notifier).toggleEdit(),
            onImportLrc: () => _showImportDialog(context),
            onPasteText: () => _showPasteTextDialog(context),
            onSearchOnline: _searchOnline,
            onManualSearch: () => _showManualSearchDialog(context),
            isSearching: _isSearching,
            attempted: lyrics.onlineMiss,
            colors: colors,
            theme: theme,
          )
        : lyrics.isEditing
        ? _EditView(song: widget.song)
        : _LyricsViewMode(
            lines: lyrics.lines,
            currentIndex: curIdx,
            style: style,
            focusColor: focusColor,
            syncOffset: Duration(milliseconds: lyrics.offsetMs),
            clock: _clock,
            progressOf: (pos) => lyrics.lineProgress(curIdx, pos),
            pulseOf: waveform?.pulseAt,
            scroll: _scroll,
            baseFontSize: _baseFontSize,
            colors: colors,
            onSeek: _seekToLine,
            onLongPress: (i) => _showLineActions(context, i, focusColor),
            onUserScrollStart: _onUserScrollStart,
            onUserScrollEnd: _onUserScrollEnd,
            keyFor: _keyFor,
            horizontalPadding: isLandscape ? AppSpacing.xl : AppSpacing.lg,
            textAlign: isLandscape ? TextAlign.left : TextAlign.left,
            translations: _translationsFor(currentSong.id, lyrics.lines),
            translationMode: _trMode,
          );

    // Em landscape, quebra body em Row: lado esquerdo (arte+info+mini controles),
    // lado direito (letras centradas). Não usa bottomNavigationBar.
    final Widget scaffoldBody = isLandscape && !lyrics.isEditing
        ? _LyricsLandscapeBody(
            song: currentSong,
            colors: colors,
            theme: theme,
            lyricsContent: bodyContent,
          )
        : bodyContent;

    return Theme(
      data: theme,
      // Contexto abaixo do Theme: menus e diálogos abertos com ele herdam o
      // tema escuro dos fundos em gradiente (senão os títulos saíam escuros
      // sobre o painel escuro).
      child: Builder(
        builder: (themedCtx) {
          _themedCtx = themedCtx;
          return BackgroundWrapper(
            child: Stack(
              children: [
                ..._lyricsGround(
                  ground: style.ground,
                  colors: ground,
                  songId: songId,
                  scheme: colors,
                ),
                // Cena animada da letra (Estilo das letras → Fundo).
                Positioned.fill(
                  child: LyricsBackdropView(
                    // No editor a cena fica parada: só gastava GPU por trás das
                    // caixas de texto.
                    animate: !lyrics.isEditing,
                    kind: style.backdrop,
                    colors: lyricsBackdropColors(
                      ref.watch(artworkPaletteProvider),
                      colors,
                    ),
                    position: _clock,
                    energyOf: waveform?.pulseAt,
                  ),
                ),
                Scaffold(
                  backgroundColor: Colors.transparent,
                  // Mini-player só em portrait — landscape já mostra controles no pane
                  bottomNavigationBar: (!isLandscape && !lyrics.isEditing)
                      ? const _LyricsMiniPlayer()
                      : null,
                  appBar: AppBar(
                    backgroundColor: Colors.transparent,
                    elevation: 0,
                    scrolledUnderElevation: 0,
                    leading: IconButton(
                      icon: const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 28,
                      ),
                      onPressed: () => context.pop(),
                    ),
                    title: Column(
                      children: [
                        Text(
                          currentSong.title,
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.2,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          currentSong.artist,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.fadedText(0.4),
                            fontWeight: FontWeight.w400,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                    actions: _buildActions(lyrics, colors),
                  ),
                  floatingActionButton: lyrics.isEditing
                      ? FloatingActionButton(
                          mini: true,
                          backgroundColor: colors.primary,
                          foregroundColor: colors.onPrimary,
                          onPressed: () => _showAddLineDialog(context),
                          child: const Icon(Icons.add_rounded),
                        )
                      : _userIsScrolling &&
                            !lyrics.isEmpty &&
                            lyrics.hasSyncedLines
                      ? FloatingActionButton.small(
                          backgroundColor: colors.surface.withValues(
                            alpha: 0.85,
                          ),
                          foregroundColor: colors.primary,
                          onPressed: _resumeAutoScroll,
                          child: const Icon(
                            Icons.my_location_rounded,
                            size: 20,
                          ),
                        )
                      : null,
                  body: scaffoldBody,
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  BuildContext? _themedCtx;

  /// Contexto com o tema da página (ver o Builder em [build]).
  BuildContext get _ctx {
    final c = _themedCtx;
    return c != null && c.mounted ? c : context;
  }

  List<Widget> _buildActions(LyricsState lyrics, ColorScheme colors) {
    final l10n = AppLocalizations.of(context);
    if (lyrics.isEditing) {
      return [
        if (lyrics.lines.any((l) => !l.isSynced))
          IconButton(
            icon: Icon(Icons.timer_rounded, size: 20, color: colors.primary),
            tooltip: l10n.lyricsQuickSyncShort,
            onPressed: _openStudio,
          ),
        if (!lyrics.isEmpty)
          IconButton(
            icon: Icon(Icons.delete_outline, size: 20, color: colors.error),
            onPressed: () => _confirmDelete(context),
          ),
        TextButton(
          onPressed: () {
            final n = ref.read(lyricsProvider.notifier);
            _flushLyricEdits(n);
            n.save();
          },
          child: Text(l10n.commonSave, style: TextStyle(color: colors.primary)),
        ),
      ];
    }
    if (!lyrics.isLoaded || lyrics.isEmpty) return [];
    final song = ref.read(playerProvider).currentSong ?? widget.song;
    final hasTr = _translationsFor(song.id, lyrics.lines) != null;
    return [
      IconButton(
        // Aceso quando a tradução está à vista.
        icon: Icon(
          Icons.translate_rounded,
          size: 20,
          color: hasTr && _trMode != TranslationMode.off
              ? colors.primary
              : null,
        ),
        tooltip: l10n.lyricsTranslate,
        onPressed: () => _onTranslatePressed(song, lyrics.lines),
      ),
      IconButton(
        icon: const Icon(Icons.brush_rounded, size: 20),
        tooltip: l10n.lyricsStyleTitle,
        onPressed: () => showLyricsStyleSheet(context),
      ),
      IconButton(
        icon: const Icon(Icons.text_fields_rounded, size: 20),
        onPressed: _cycleFontSize,
      ),
      IconButton(
        icon: const Icon(Icons.more_vert_rounded, size: 20),
        onPressed: () => _showMenu(context, colors, lyrics),
      ),
    ];
  }

  // ── Menu ⋮ ──

  void _showMenu(BuildContext context, ColorScheme colors, LyricsState lyrics) {
    final theme = Theme.of(_ctx);
    showModalBottomSheet(
      context: _ctx,
      backgroundColor: colors.surfaceContainer,
      // isScrollControlled: o sheet pode crescer além de ~9/16 da tela; com
      // o SingleChildScrollView abaixo a lista nunca estoura ("BOTTOM
      // OVERFLOWED") em janelas baixas (desktop) — apenas rola.
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppSpacing.radiusXl),
        ),
      ),
      builder: (ctx) {
        final l10n = AppLocalizations.of(ctx);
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
                ListTile(
                  leading: const Icon(Icons.brush_rounded),
                  title: Text(l10n.lyricsStyleTitle),
                  subtitle: Text(
                    '${lyricsMotionLabel(l10n, ref.read(lyricsStyleProvider).motion)}'
                    ' · ${lyricsEffectLabel(l10n, ref.read(lyricsStyleProvider).effect)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.fadedText(0.4),
                    ),
                  ),
                  onTap: () {
                    ctx.pop();
                    showLyricsStyleSheet(context);
                  },
                ),
                Builder(
                  builder: (_) {
                    final song =
                        ref.read(playerProvider).currentSong ?? widget.song;
                    final has = _translationsFor(song.id, lyrics.lines) != null;
                    return ListTile(
                      leading: const Icon(Icons.translate_rounded),
                      title: Text(
                        has ? l10n.lyricsTranslationEdit : l10n.lyricsTranslate,
                      ),
                      subtitle: Text(
                        l10n.lyricsTranslationDesc,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.fadedText(0.4),
                        ),
                      ),
                      onTap: () {
                        ctx.pop();
                        _openTranslationEditor(song, lyrics.lines);
                      },
                    );
                  },
                ),
                // Só Android tem overlay por cima de outras apps.
                if (Platform.isAndroid) const FloatingLyricsTile(),
                ListTile(
                  leading: Icon(Icons.touch_app_rounded, color: colors.primary),
                  title: Text(l10n.lyricsStudioTitle),
                  subtitle: Text(
                    l10n.lyricsStudioDesc,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.fadedText(0.4),
                    ),
                  ),
                  onTap: () {
                    ctx.pop();
                    _openStudio();
                  },
                ),
                if (lyrics.hasSyncedLines)
                  ListTile(
                    leading: const Icon(Icons.av_timer_rounded),
                    title: Text(l10n.lyricsSyncAdjust),
                    subtitle: Text(
                      lyrics.offsetMs == 0
                          ? l10n.lyricsSyncAdjustDesc
                          : _fmtOffset(lyrics.offsetMs),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.fadedText(0.4),
                      ),
                    ),
                    onTap: () {
                      ctx.pop();
                      _showSyncAdjust(context, colors);
                    },
                  ),
                ListTile(
                  leading: const Icon(Icons.travel_explore_rounded),
                  title: Text(l10n.lyricsSearchOnline),
                  subtitle: Text(
                    l10n.lyricsSearchOnlineDescription,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.fadedText(0.4),
                    ),
                  ),
                  onTap: () {
                    ctx.pop();
                    _searchOnline();
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.copy_rounded),
                  title: Text(l10n.lyricsCopy),
                  onTap: () {
                    ctx.pop();
                    _copyLyrics(colors);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.download_rounded),
                  title: Text(l10n.lyricsImportLrc),
                  onTap: () {
                    ctx.pop();
                    _showImportDialog(context);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.text_snippet_outlined),
                  title: Text(l10n.lyricsPastePlain),
                  onTap: () {
                    ctx.pop();
                    _showPasteTextDialog(context);
                  },
                ),
                ListTile(
                  leading: Icon(Icons.image_outlined, color: colors.primary),
                  title: Text(AppLocalizations.of(context).lyricsSharePoster),
                  subtitle: Text(
                    AppLocalizations.of(context).lyricsSharePosterDesc,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.fadedText(0.4),
                    ),
                  ),
                  onTap: () {
                    ctx.pop();
                    _shareLyricsPoster(context);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.text_snippet_rounded),
                  title: Text(l10n.lyricsExportLrc),
                  onTap: () {
                    ctx.pop();
                    _exportLrc(context);
                  },
                ),
                const SizedBox(height: AppSpacing.md),
              ],
            ),
          ),
        );
      },
    );
  }

  // ── Animação e sincronização ────────────────────────────────

  void _openStudio() {
    final n = ref.read(lyricsProvider.notifier);
    _flushLyricEdits(n);
    n.save();
    final song = ref.read(playerProvider).currentSong ?? widget.song;
    Navigator.of(context).push(AppPageRoute(page: _SyncStudioPage(song: song)));
  }

  /// "Guardar como momento" / "Remover dos momentos" para a linha.
  Widget _momentTile(
    BuildContext ctx,
    LyricLine line,
    Color focus,
    TextStyle? sub,
  ) {
    final l10n = AppLocalizations.of(ctx);
    final song = ref.read(playerProvider).currentSong ?? widget.song;
    final notifier = ref.read(momentsProvider.notifier);
    final saved = notifier.find(song.id, line.text);
    return ListTile(
      leading: Icon(
        saved != null ? Icons.bookmark_rounded : Icons.bookmark_add_outlined,
        color: focus,
      ),
      title: Text(saved != null ? l10n.momentsRemove : l10n.momentsSave),
      subtitle: saved != null ? null : Text(l10n.momentsSaveDesc, style: sub),
      onTap: () {
        ctx.pop();
        HapticFeedback.mediumImpact();
        final messenger = ScaffoldMessenger.of(context);
        if (saved != null) {
          notifier.remove(saved.id);
          messenger.showSnackBar(
            SnackBar(
              content: Text(l10n.momentsRemoved),
              duration: const Duration(seconds: 2),
            ),
          );
          return;
        }
        // Guarda o ponto em que a linha acende na música (respeita o ajuste).
        Duration? at;
        if (line.timestamp != null) {
          final t =
              line.timestamp! -
              Duration(milliseconds: ref.read(lyricsProvider).offsetMs);
          at = t.isNegative ? Duration.zero : t;
        }
        notifier.add(song, line.text, at);
        messenger.showSnackBar(
          SnackBar(
            content: Text(l10n.momentsSaved),
            duration: const Duration(seconds: 3),
            action: SnackBarAction(
              label: l10n.momentsOpen,
              onPressed: () => context.push('/moments'),
            ),
          ),
        );
      },
    );
  }

  /// Toque longo numa linha: tocar daqui, marcar agora, copiar, partilhar.
  void _showLineActions(BuildContext context, int index, Color focus) {
    final lines = ref.read(lyricsProvider).lines;
    if (index < 0 || index >= lines.length) return;
    final line = lines[index];
    final colors = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    showModalBottomSheet(
      context: _ctx,
      backgroundColor: colors.surfaceContainer,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppSpacing.radiusXl),
        ),
      ),
      builder: (ctx) {
        final l10n = AppLocalizations.of(ctx);
        final sub = theme.textTheme.bodySmall?.copyWith(
          color: colors.fadedText(0.4),
        );
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.lg,
                  AppSpacing.lg,
                  AppSpacing.sm,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 4,
                      height: 40,
                      decoration: BoxDecoration(
                        color: focus,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Text(
                        line.text,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (line.isSynced)
                      Text(
                        line.formattedTimestamp,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: focus,
                          fontFeatures: const [ui.FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),
              ),
              if (!line.isEmpty) _momentTile(ctx, line, focus, sub),
              if (line.isSynced)
                ListTile(
                  leading: const Icon(Icons.play_arrow_rounded),
                  title: Text(l10n.lyricsLinePlayFrom),
                  onTap: () {
                    ctx.pop();
                    _seekToLine(line.timestamp);
                    if (!ref.read(playerProvider).isPlaying) {
                      ref.read(playerProvider.notifier).togglePlayPause();
                    }
                  },
                ),
              ListTile(
                leading: Icon(Icons.touch_app_rounded, color: focus),
                title: Text(l10n.lyricsLineSyncNow),
                subtitle: Text(l10n.lyricsLineSyncNowDesc, style: sub),
                onTap: () {
                  ctx.pop();
                  HapticFeedback.mediumImpact();
                  // Tempo da música → tempo da letra (o ajuste adianta).
                  final at =
                      _clock.value +
                      Duration(milliseconds: ref.read(lyricsProvider).offsetMs);
                  ref
                      .read(lyricsProvider.notifier)
                      .updateLine(index, timestamp: at);
                  ref.read(lyricsProvider.notifier).save();
                },
              ),
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: Text(l10n.lyricsLineCopy),
                onTap: () {
                  ctx.pop();
                  Clipboard.setData(ClipboardData(text: line.text));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(l10n.lyricsLineCopied),
                      duration: const Duration(seconds: 2),
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.image_outlined),
                title: Text(l10n.lyricsLineShare),
                onTap: () {
                  ctx.pop();
                  ShareService.shareLyrics(
                    context: context,
                    song: ref.read(playerProvider).currentSong ?? widget.song,
                    lines: ref.read(lyricsProvider).lines,
                    highlightIndex: index,
                    palette: ref.read(artworkPaletteProvider),
                  );
                },
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
          ),
        );
      },
    );
  }

  /// "+0,3 s" / "−1,0 s" — positivo = letra mais cedo.
  String _fmtOffset(int ms) {
    final s = (ms.abs() / 1000).toStringAsFixed(1);
    final local = Localizations.localeOf(context).languageCode == 'pt'
        ? s.replaceAll('.', ',')
        : s;
    return '${ms > 0
        ? '+'
        : ms < 0
        ? '−'
        : ''}$local s';
  }

  void _showSyncAdjust(BuildContext context, ColorScheme colors) {
    final theme = Theme.of(context);
    showModalBottomSheet(
      context: _ctx,
      backgroundColor: colors.surfaceContainer,
      // Sem véu escuro: o utilizador vê a letra a mudar enquanto ajusta.
      barrierColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppSpacing.radiusXl),
        ),
      ),
      builder: (ctx) => Consumer(
        builder: (ctx, ref, _) {
          final l10n = AppLocalizations.of(ctx);
          final offset = ref.watch(lyricsProvider.select((s) => s.offsetMs));
          final notifier = ref.read(lyricsProvider.notifier);
          Widget step(int delta) => Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                ),
                onPressed: () {
                  HapticFeedback.selectionClick();
                  notifier.setOffset(offset + delta);
                },
                child: Text(_fmtOffset(delta).replaceAll(' s', '')),
              ),
            ),
          );
          final hint = theme.textTheme.labelSmall?.copyWith(
            color: colors.fadedText(0.5),
          );
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    l10n.lyricsSyncAdjust,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    _fmtOffset(offset),
                    style: theme.textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Row(children: [step(-500), step(-100), step(100), step(500)]),
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('← ${l10n.lyricsSyncLater}', style: hint),
                      Text('${l10n.lyricsSyncEarlier} →', style: hint),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    l10n.lyricsSyncHint,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.fadedText(0.5),
                    ),
                  ),
                  if (offset != 0) ...[
                    const SizedBox(height: AppSpacing.sm),
                    TextButton(
                      onPressed: () => notifier.setOffset(0),
                      child: Text(l10n.lyricsSyncReset),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // ── Dialogs ─────────────────────────────────────────────────

  void _showAddLineDialog(BuildContext context) {
    final position = ref.read(playerProvider).position;
    final controller = TextEditingController();
    final l10n = AppLocalizations.of(context);
    showDialog(
      context: _ctx,
      builder: (ctx) {
        final c = Theme.of(ctx).colorScheme;
        return AlertDialog(
          title: Text(l10n.lyricsNewLine),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: c.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '⏱ ${_fmtDuration(position)}',
                  style: TextStyle(
                    color: c.primary,
                    fontSize: 13,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: l10n.lyricsTextHint,
                  border: const OutlineInputBorder(),
                ),
                maxLines: 2,
                textCapitalization: TextCapitalization.sentences,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => ctx.pop(),
              child: Text(l10n.commonCancel),
            ),
            FilledButton(
              onPressed: () {
                if (controller.text.trim().isNotEmpty) {
                  // Antes de inserir: a linha nova pode mudar os índices.
                  _flushLyricEdits(ref.read(lyricsProvider.notifier));
                  ref
                      .read(lyricsProvider.notifier)
                      .addLine(
                        timestamp: position,
                        text: controller.text.trim(),
                      );
                }
                ctx.pop();
              },
              child: Text(l10n.lyricsAdd),
            ),
          ],
        );
      },
    );
  }

  void _showImportDialog(BuildContext context) {
    final controller = TextEditingController();
    final l10n = AppLocalizations.of(context);
    showDialog(
      context: _ctx,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.lyricsImportLrc),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              l10n.lyricsImportHint,
              style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                color: Theme.of(ctx).colorScheme.fadedText(0.4),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: '[00:12.50]Primeira linha...',
                border: OutlineInputBorder(),
              ),
              maxLines: 10,
              style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => ctx.pop(),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () {
              final text = controller.text.trim();
              if (text.isNotEmpty)
                ref.read(lyricsProvider.notifier).importLrc(text);
              ctx.pop();
            },
            child: Text(l10n.commonImport),
          ),
        ],
      ),
    );
  }

  void _showPasteTextDialog(BuildContext context) {
    final controller = TextEditingController();
    final l10n = AppLocalizations.of(context);
    showDialog(
      context: _ctx,
      builder: (ctx) {
        final dc = Theme.of(ctx).colorScheme;
        return AlertDialog(
          title: Text(l10n.lyricsPasteTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.lyricsPasteHint,
                style: Theme.of(
                  ctx,
                ).textTheme.bodySmall?.copyWith(color: dc.fadedText(0.4)),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: controller,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Primeira linha\nSegunda linha...',
                  border: OutlineInputBorder(),
                ),
                maxLines: 10,
                textCapitalization: TextCapitalization.sentences,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => ctx.pop(),
              child: Text(l10n.commonCancel),
            ),
            FilledButton(
              onPressed: () {
                final text = controller.text.trim();
                if (text.isNotEmpty) {
                  final n = ref.read(lyricsProvider.notifier);
                  for (final l
                      in text
                          .split('\n')
                          .map((l) => l.trim())
                          .where((l) => l.isNotEmpty)) {
                    n.addLine(text: l);
                  }
                  n.save();
                }
                ctx.pop();
              },
              child: Text(l10n.lyricsAdd),
            ),
          ],
        );
      },
    );
  }

  // ── Busca manual (seletor de candidatos) ────────────────────

  Future<void> _showManualSearchDialog(BuildContext context) async {
    final song = ref.read(playerProvider).currentSong ?? widget.song;
    // Garante que o provider está vinculado a esta música antes de importar.
    await ref.read(lyricsProvider.notifier).loadForSong(song.id);
    if (!mounted) return;

    final hit = await showModalBottomSheet<LyricsHit>(
      context: _ctx,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppSpacing.radiusXl),
        ),
      ),
      builder: (ctx) => _ManualSearchSheet(
        initialTitle: song.title,
        initialArtist: song.artist,
      ),
    );
    if (hit == null || !mounted) return;

    // Mesmo guard de corrida da busca automática: a faixa pode ter avançado
    // com o bottom sheet aberto. Grava na chave de origem (song.id) e só mostra
    // se ainda for a música atual.
    final lines = hit.toLines();
    if (lines == null || lines.isEmpty) return;
    await ref.read(lyricsProvider.notifier).applyOnlineResult(song.id, lines);
    if (!mounted || _currentSongId() != song.id) return;
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.lyricsLinesFound(lines.length)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _shareLyricsPoster(BuildContext context) {
    final lyrics = ref.read(lyricsProvider);
    final position = ref.read(playerProvider).position;
    final song = ref.read(playerProvider).currentSong ?? widget.song;
    final palette = ref.read(artworkPaletteProvider);
    final hl = lyrics.currentLineIndex(position);
    ShareService.shareLyrics(
      context: context,
      song: song,
      lines: lyrics.lines,
      highlightIndex: hl >= 0 ? hl : null,
      palette: palette,
    );
  }

  void _exportLrc(BuildContext context) {
    final lrc = ref.read(lyricsProvider.notifier).exportLrc();
    final l10n = AppLocalizations.of(context);
    showDialog(
      context: _ctx,
      builder: (ctx) {
        final c = Theme.of(ctx).colorScheme;
        return AlertDialog(
          title: Text(l10n.lyricsExportLrc),
          content: Container(
            constraints: const BoxConstraints(maxHeight: 300),
            child: SingleChildScrollView(
              child: SelectableText(
                lrc,
                style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => ctx.pop(),
              child: Text(
                l10n.commonClose,
                style: TextStyle(color: c.onSurface),
              ),
            ),
            FilledButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: lrc));
                ctx.pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(l10n.lyricsLrcCopied),
                    duration: const Duration(seconds: 2),
                  ),
                );
              },
              child: Text(l10n.lyricsCopy2),
            ),
          ],
        );
      },
    );
  }

  void _confirmDelete(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    showDialog(
      context: _ctx,
      builder: (ctx) {
        final c = Theme.of(ctx).colorScheme;
        return AlertDialog(
          title: Text(l10n.lyricsDeleteTitle),
          content: Text(l10n.lyricsDeleteBody),
          actions: [
            TextButton(
              onPressed: () => ctx.pop(),
              child: Text(l10n.commonCancel),
            ),
            TextButton(
              onPressed: () {
                _pendingLyricTimer?.cancel();
                _pendingLyricEdits.clear();
                ref.read(lyricsProvider.notifier).deleteAll();
                ctx.pop();
              },
              child: Text(l10n.lyricsDelete, style: TextStyle(color: c.error)),
            ),
          ],
        );
      },
    );
  }

  static String _fmtDuration(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds.remainder(60);
    final cs = (d.inMilliseconds.remainder(1000) / 10).round();
    return '$m:${s.toString().padLeft(2, '0')}.${cs.toString().padLeft(2, '0')}';
  }
}

// ============================================================
// BUSCA MANUAL — bottom sheet com seletor de candidatos LRCLIB
// Permite ajustar título/artista e escolher entre vários resultados,
// com badge de "sincronizada" e duração para acertar a faixa certa.
// ============================================================

class _ManualSearchSheet extends StatefulWidget {
  const _ManualSearchSheet({
    required this.initialTitle,
    required this.initialArtist,
  });

  final String initialTitle;
  final String initialArtist;

  @override
  State<_ManualSearchSheet> createState() => _ManualSearchSheetState();
}

class _ManualSearchSheetState extends State<_ManualSearchSheet> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _artistCtrl;
  bool _loading = false;
  bool _searched = false;
  List<LyricsHit> _results = const [];

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.initialTitle);
    _artistCtrl = TextEditingController(text: widget.initialArtist);
    // Primeira busca automática com os dados da faixa atual.
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _artistCtrl.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final hits = await LyricsFetchService.search(
        title: _titleCtrl.text.trim(),
        artist: _artistCtrl.text.trim(),
      );
      if (mounted) {
        setState(() {
          _results = hits;
          _searched = true;
        });
      }
    } on LyricsNetworkException {
      // Falha de rede: não apresenta "nada encontrado" (seria enganoso) — avisa
      // para tentar de novo. _searched fica false → o utilizador pode repetir.
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context).lyricsSearchError('sem conexão'),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (_) {
      if (mounted) setState(() => _searched = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _fmt(Duration? d) {
    if (d == null) return '';
    final m = d.inMinutes;
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final viewInsets = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsets),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        minChildSize: 0.4,
        maxChildSize: 0.95,
        builder: (ctx, scrollCtrl) => SafeArea(
          child: Column(
            children: [
              const SizedBox(height: AppSpacing.xs),
              Container(
                width: 32,
                height: 4,
                decoration: BoxDecoration(
                  color: c.outline.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.md,
                  AppSpacing.lg,
                  AppSpacing.sm,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.lyricsManualSearchTitle,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      l10n.lyricsManualSearchHint,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: c.fadedText(0.45),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    TextField(
                      controller: _titleCtrl,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: l10n.lyricsFieldTitle,
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    TextField(
                      controller: _artistCtrl,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _run(),
                      decoration: InputDecoration(
                        labelText: l10n.lyricsFieldArtist,
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _loading ? null : _run,
                        icon: _loading
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.search_rounded, size: 18),
                        label: Text(l10n.lyricsSearchAction),
                      ),
                    ),
                  ],
                ),
              ),
              if (_searched && !_loading && _results.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      l10n.lyricsResultsCount(_results.length),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: c.fadedText(0.4),
                      ),
                    ),
                  ),
                ),
              const Divider(height: AppSpacing.md),
              Expanded(
                child: _loading && _results.isEmpty
                    ? const Center(child: CircularProgressIndicator())
                    : (_searched && _results.isEmpty)
                    ? Center(
                        child: Text(
                          l10n.lyricsNoResults,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: c.fadedText(0.4),
                          ),
                        ),
                      )
                    : ListView.separated(
                        controller: scrollCtrl,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm,
                          vertical: AppSpacing.xs,
                        ),
                        itemCount: _results.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 2),
                        itemBuilder: (_, i) {
                          final h = _results[i];
                          return ListTile(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                AppSpacing.radiusMd,
                              ),
                            ),
                            title: Text(
                              h.trackName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              [
                                h.artistName,
                                if (h.albumName?.isNotEmpty ?? false)
                                  h.albumName,
                                if (h.duration != null) _fmt(h.duration),
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: h.hasSynced
                                ? Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: c.primary.withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      l10n.lyricsSyncedBadge,
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            color: c.primary,
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  )
                                : null,
                            onTap: () => Navigator.of(context).pop(h),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================
// LYRICS MINI-PLAYER — barra inferior fixa na tela de letras
// Premium: título/artista + heart, slider e transport compacto.
// ============================================================

/// Camadas do chão da letra (por baixo da cena animada).
///
/// - Capa: a capa desfocada com véu, que segue o tema (clássico).
/// - Capa + cor: a capa bem presente, tingida pelo gradiente das cores dela
///   e com uma sombra suave em baixo, onde fica o mini leitor.
/// - Gradiente / personalizado: só o gradiente, em diagonal.
List<Widget> _lyricsGround({
  required LyricsGround ground,
  required List<Color>? colors,
  required int songId,
  required ColorScheme scheme,
}) {
  if (colors == null) {
    return [
      _BlurredArtworkBg(songId: songId, opacity: 0.35),
      // Véu sobre a capa desfocada: escuro no escuro, claro no claro.
      Container(
        color: scheme.brightness == Brightness.light
            ? scheme.surface.withValues(alpha: 0.78)
            : Colors.black.withValues(alpha: 0.5),
      ),
    ];
  }
  final gradient = DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: colors,
      ),
    ),
  );
  if (ground != LyricsGround.cover) {
    return [
      const Positioned.fill(child: ColoredBox(color: Colors.black)),
      Positioned.fill(child: gradient),
    ];
  }
  return [
    const Positioned.fill(child: ColoredBox(color: Colors.black)),
    _BlurredArtworkBg(songId: songId, opacity: 0.9),
    Positioned.fill(child: Opacity(opacity: 0.72, child: gradient)),
    const Positioned.fill(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x00000000), Color(0x00000000), Color(0x8C000000)],
            stops: [0, 0.55, 1],
          ),
        ),
      ),
    ),
  ];
}
