// ignore_for_file: curly_braces_in_flow_control_structures, unused_element_parameter
part of '../now_playing_page.dart';

// ============================================================
// ESTÚDIO DE SINCRONIZAÇÃO
// ============================================================
//
// Marcar uma letra inteira tem de ser rápido e perdoar erros:
// - o toque conta no DOWN (não no up) e desconta o tempo de reação;
// - a posição vem do PlaybackClock (precisão de frame, não 100–200 ms);
// - pode-se abrandar a música (0,75× / 0,5×) só enquanto se marca;
// - Desfazer recua a música 3 s antes da linha anterior;
// - tocar numa linha recomeça a partir dela (com 3 s de pré-escuta);
// - a faixa do tempo mostra as marcas a passar pela agulha, sobre a
//   energia real da música — dá para ver se o toque caiu no ataque da voz;
// - tudo é gravado de uma vez no fim, sem reordenar o texto.

class _SyncStudioPage extends ConsumerStatefulWidget {
  const _SyncStudioPage({required this.song});
  final Song song;

  @override
  ConsumerState<_SyncStudioPage> createState() => _SyncStudioPageState();
}

class _SyncStudioPageState extends ConsumerState<_SyncStudioPage>
    with TickerProviderStateMixin {
  static const _latencyKey = 'lyrics_tap_latency_v1';
  static const _preRoll = Duration(seconds: 3);
  static const _speeds = [1.0, 0.75, 0.5];

  late final PlaybackClock _clock;
  late final AnimationController _tapFx;
  final _scroll = ScrollController();
  final _keys = <int, GlobalKey>{};
  final _focusNode = FocusNode();

  late List<Duration?> _stamps;
  late List<String> _texts;
  int _idx = 0;
  int _lastStamped = -1;
  final _history = <(int, Duration?)>[];
  int _latencyMs = 150;
  double _speed = 1.0;
  late final double _originalSpeed;
  late final int _offsetMs;
  late final String? _songId;
  bool _committed = false;

  static String _draftKey(String id) => 'lyrics_studio_draft_v1_$id';

  /// Rascunho gravado a cada marca: se o app fechar ou algo correr mal, o
  /// trabalho continua lá ao reabrir o Estúdio.
  Future<void> _saveDraft() async {
    final id = _songId;
    if (id == null) return;
    final p = await SharedPreferences.getInstance();
    await p.setString(
      _draftKey(id),
      jsonEncode({
        'texts': _texts,
        'stamps': [for (final s in _stamps) s?.inMilliseconds],
      }),
    );
  }

  Future<void> _restoreDraft() async {
    final id = _songId;
    if (id == null) return;
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_draftKey(id));
    if (raw == null) return;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final texts = (m['texts'] as List).cast<String>();
      // Só vale se a letra não mudou entretanto.
      if (texts.length != _texts.length ||
          !List.generate(
            texts.length,
            (i) => texts[i] == _texts[i],
          ).every((b) => b)) {
        return;
      }
      final stamps = [
        for (final v in m['stamps'] as List)
          v == null ? null : Duration(milliseconds: v as int),
      ];
      if (!mounted) return;
      setState(() {
        _stamps = stamps;
        final open = _stamps.indexWhere((t) => t == null);
        _idx = open < 0 ? _stamps.length : open;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _centerOn(_idx));
    } catch (_) {}
  }

  Future<void> _clearDraft() async {
    final id = _songId;
    if (id == null) return;
    final p = await SharedPreferences.getInstance();
    await p.remove(_draftKey(id));
  }

  @override
  void initState() {
    super.initState();
    final lyrics = ref.read(lyricsProvider);
    _songId = lyrics.songId;
    _texts = [for (final l in lyrics.lines) l.text];
    _stamps = [for (final l in lyrics.lines) l.timestamp];
    _offsetMs = lyrics.offsetMs;
    // A faixa fica presa enquanto o Estúdio está aberto.
    ref.read(playerProvider.notifier).holdTrack = true;
    _restoreDraft();
    // Começa na primeira linha sem marca; tudo marcado = refazer do início.
    final firstOpen = _stamps.indexWhere((t) => t == null);
    _idx = firstOpen < 0 ? 0 : firstOpen;

    final player = ref.read(playerProvider);
    _originalSpeed = ref.read(audioSettingsProvider).playbackSpeed;
    _speed = _originalSpeed;
    _clock = PlaybackClock(this, initial: player.position)
      ..playing = player.isPlaying
      ..speed = _speed;
    ref.listenManual(playerProvider.select((s) => s.position), (_, p) {
      _clock.report(p);
    });
    ref.listenManual(playerProvider.select((s) => s.isPlaying), (_, v) {
      _clock.playing = v;
      if (mounted) setState(() {});
    });
    _tapFx = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
    SharedPreferences.getInstance().then((p) {
      final v = p.getInt(_latencyKey);
      if (v != null && mounted) setState(() => _latencyMs = v);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _centerOn(_idx));
  }

  @override
  void dispose() {
    ref.read(playerProvider.notifier).holdTrack = false;
    if (_speed != _originalSpeed) {
      ref.read(playerProvider.notifier).setSpeed(_originalSpeed);
    }
    _clock.dispose();
    _tapFx.dispose();
    _scroll.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  GlobalKey _keyFor(int i) => _keys.putIfAbsent(i, () => GlobalKey());

  void _centerOn(int i) {
    final ctx = _keys[i]?.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.4,
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
    );
  }

  // ── Ações ──────────────────────────────────────────────────

  /// Tempo da música agora, em tempo da letra, já sem o atraso do dedo.
  Duration _stampNow() {
    final music =
        _clock.value - Duration(milliseconds: (_latencyMs * _speed).round());
    final ms = music.inMilliseconds + _offsetMs;
    return Duration(milliseconds: ms < 0 ? 0 : ms);
  }

  void _stamp() {
    if (_idx >= _stamps.length) {
      _reviewAndClose();
      return;
    }
    var t = _stampNow();
    // Nunca antes da linha anterior (toques duplos rápidos).
    final prev = _idx > 0 ? _stamps[_idx - 1] : null;
    if (prev != null && t <= prev) t = prev + const Duration(milliseconds: 40);
    HapticFeedback.mediumImpact();
    _tapFx.forward(from: 0);
    setState(() {
      _history.add((_idx, _stamps[_idx]));
      _stamps[_idx] = t;
      // Marcas antigas das próximas linhas que ficaram para trás deixam de
      // valer — seriam reordenadas para antes desta.
      for (var k = _idx + 1; k < _stamps.length; k++) {
        final s = _stamps[k];
        if (s != null && s <= t) _stamps[k] = null;
      }
      _lastStamped = _idx;
      _idx++;
    });
    _saveDraft();
    WidgetsBinding.instance.addPostFrameCallback((_) => _centerOn(_idx));
  }

  void _undo() {
    if (_history.isEmpty) return;
    HapticFeedback.selectionClick();
    final (i, old) = _history.removeLast();
    setState(() {
      _stamps[i] = old;
      _idx = i;
      _lastStamped = _history.isEmpty ? -1 : _history.last.$1;
    });
    _saveDraft();
    _seekBefore(i);
    WidgetsBinding.instance.addPostFrameCallback((_) => _centerOn(i));
  }

  /// Recomeça na linha [i]: a música volta 3 s antes da marca anterior.
  void _jumpTo(int i) {
    HapticFeedback.selectionClick();
    setState(() => _idx = i);
    _seekBefore(i);
    WidgetsBinding.instance.addPostFrameCallback((_) => _centerOn(i));
  }

  void _seekBefore(int i) {
    Duration? anchor;
    for (var k = i - 1; k >= 0 && anchor == null; k--) {
      anchor = _stamps[k];
    }
    anchor ??= _stamps[i];
    if (anchor == null) return;
    final music = anchor - Duration(milliseconds: _offsetMs) - _preRoll;
    final target = music.isNegative ? Duration.zero : music;
    ref.read(playerProvider.notifier).seek(target);
    _clock.jump(target);
  }

  void _rewind5() {
    final t = _clock.value - const Duration(seconds: 5);
    final target = t.isNegative ? Duration.zero : t;
    ref.read(playerProvider.notifier).seek(target);
    _clock.jump(target);
  }

  void _nudgeLast(int deltaMs) {
    if (_lastStamped < 0) return;
    final t = _stamps[_lastStamped];
    if (t == null) return;
    HapticFeedback.selectionClick();
    final ms = (t.inMilliseconds + deltaMs).clamp(0, 1 << 30);
    setState(() => _stamps[_lastStamped] = Duration(milliseconds: ms));
    _saveDraft();
  }

  void _cycleSpeed() {
    final next = _speeds[(_speeds.indexOf(_speed) + 1) % _speeds.length];
    HapticFeedback.selectionClick();
    setState(() => _speed = next);
    ref.read(playerProvider.notifier).setSpeed(next);
    _clock.speed = next;
  }

  /// Duplo toque numa linha: corrige o texto sem sair do Estúdio.
  Future<void> _editText(int i) async {
    final l10n = AppLocalizations.of(context);
    final ctrl = TextEditingController(text: _texts[i]);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.lyricsEdit),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: null,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: Text(l10n.commonSave),
          ),
        ],
      ),
    );
    ctrl.dispose();
    final v = result?.trim();
    if (v == null || v.isEmpty || v == _texts[i]) return;
    setState(() => _texts[i] = v);
    if (ref.read(lyricsProvider).songId == _songId) {
      ref.read(lyricsProvider.notifier).updateLine(i, text: v);
      await ref.read(lyricsProvider.notifier).save();
    }
    _saveDraft();
  }

  Future<void> _commit() async {
    if (_committed) return;
    _committed = true;
    final id = _songId;
    final notifier = ref.read(lyricsProvider.notifier);
    if (id != null && ref.read(lyricsProvider).songId != id) {
      // A letra visível já é de outra música: grava direto na certa.
      final ts = normalizeTimestamps(_stamps);
      await LyricsService.init();
      final current = LyricsService.load(id);
      if (current.length == ts.length) {
        await LyricsService.save(id, [
          for (var i = 0; i < ts.length; i++)
            current[i].copyWith(
              timestamp: ts[i],
              clearTimestamp: ts[i] == null,
            ),
        ]);
      }
    } else {
      await notifier.applyTimestamps(_stamps);
    }
    await _clearDraft();
  }

  Future<void> _close() async {
    await _commit();
    if (mounted) context.pop();
  }

  /// Fim: grava, volta 2 s antes da primeira linha e toca — o utilizador
  /// vê o resultado de imediato na tela de letras.
  Future<void> _reviewAndClose() async {
    await _commit();
    final first = ref
        .read(lyricsProvider)
        .lines
        .firstWhere((l) => l.isSynced, orElse: () => const LyricLine(text: ''));
    if (first.timestamp != null) {
      final t =
          first.timestamp! -
          Duration(milliseconds: _offsetMs) -
          const Duration(seconds: 2);
      ref.read(playerProvider.notifier).seek(t.isNegative ? Duration.zero : t);
    }
    if (!ref.read(playerProvider).isPlaying) {
      ref.read(playerProvider.notifier).togglePlayPause();
    }
    if (mounted) context.pop();
  }

  Future<void> _editLatency() async {
    final l10n = AppLocalizations.of(context);
    var v = _latencyMs.toDouble();
    final result = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(l10n.lyricsStudioLatency),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n.lyricsStudioLatencyDesc),
              const SizedBox(height: AppSpacing.md),
              Text(
                '${v.round()} ms',
                style: Theme.of(ctx).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
              Slider(
                value: v,
                min: 0,
                max: 400,
                divisions: 40,
                onChanged: (x) => setD(() => v = x),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(l10n.commonCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, v.round()),
              child: Text(l10n.commonSave),
            ),
          ],
        ),
      ),
    );
    if (result == null) return;
    setState(() => _latencyMs = result);
    final p = await SharedPreferences.getInstance();
    await p.setInt(_latencyKey, result);
  }

  // ── UI ─────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final focus = ref
        .watch(lyricsStyleProvider)
        .resolveFocus(
          colors,
          artwork: ref.watch(artworkPaletteProvider)?.vibrant,
        );
    final waveform = ref.watch(
      waveformProvider(
        ref.watch(playerProvider.select((s) => s.currentSong?.uri)) ?? '',
      ),
    );
    final isPlaying = ref.watch(playerProvider.select((s) => s.isPlaying));
    final done = _idx >= _texts.length;
    final stampedCount = _stamps.where((t) => t != null).length;

    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      // Espaço / Enter marcam (Windows e teclados físicos); ⌫ desfaz.
      onKeyEvent: (_, e) {
        if (e is! KeyDownEvent) return KeyEventResult.ignored;
        if (e.logicalKey == LogicalKeyboardKey.space ||
            e.logicalKey == LogicalKeyboardKey.enter) {
          _stamp();
          return KeyEventResult.handled;
        }
        if (e.logicalKey == LogicalKeyboardKey.backspace) {
          _undo();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _close();
        },
        child: BackgroundWrapper(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              leading: IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: _close,
              ),
              title: Column(
                children: [
                  Text(
                    l10n.lyricsStudioTitle,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '$stampedCount / ${_texts.length}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.fadedText(0.5),
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: _close,
                  child: Text(
                    l10n.lyricsQuickSyncDone,
                    style: TextStyle(color: focus),
                  ),
                ),
              ],
            ),
            body: Column(
              children: [
                Expanded(child: _buildList(theme, colors, focus, l10n)),
                _TimeLane(
                  clock: _clock,
                  stamps: _stamps,
                  offsetMs: _offsetMs,
                  focus: focus,
                  base: colors.onSurface,
                  pulseAt: waveform?.pulseAt,
                ),
                _buildControls(theme, colors, focus, l10n, isPlaying, done),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildList(
    ThemeData theme,
    ColorScheme colors,
    Color focus,
    AppLocalizations l10n,
  ) {
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (r) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.transparent,
          Colors.black,
          Colors.black,
          Colors.transparent,
        ],
        stops: [0, 0.08, 0.9, 1],
      ).createShader(r),
      child: ListView(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          24,
          AppSpacing.lg,
          120,
        ),
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: Text(
              l10n.lyricsStudioJumpHint,
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.fadedText(0.4),
              ),
            ),
          ),
          for (var i = 0; i < _texts.length; i++)
            _StudioRow(
              key: _keyFor(i),
              text: _texts[i],
              stamp: _stamps[i],
              state: i == _idx
                  ? _RowState.target
                  : i < _idx
                  ? _RowState.past
                  : _RowState.future,
              justStamped: i == _lastStamped,
              focus: focus,
              onTap: () => _jumpTo(i),
              onDoubleTap: () => _editText(i),
            ),
        ],
      ),
    );
  }

  Widget _buildControls(
    ThemeData theme,
    ColorScheme colors,
    Color focus,
    AppLocalizations l10n,
    bool isPlaying,
    bool done,
  ) {
    final onFocus =
        ThemeData.estimateBrightnessForColor(focus) == Brightness.dark
        ? Colors.white
        : Colors.black;
    final nextText = done ? l10n.lyricsStudioAllDone : _texts[_idx];
    final after = !done && _idx + 1 < _texts.length ? _texts[_idx + 1] : null;
    String fmtSpeed(double s) =>
        '${s.toStringAsFixed(s == 1 ? 0 : 2).replaceAll('.', ',')}×';

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.sm,
          AppSpacing.md,
          AppSpacing.md,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Transporte
            Row(
              children: [
                _RoundBtn(icon: Icons.replay_5_rounded, onTap: _rewind5),
                const SizedBox(width: 8),
                _RoundBtn(
                  icon: Icons.undo_rounded,
                  tooltip: l10n.lyricsStudioUndo,
                  onTap: _history.isEmpty ? null : _undo,
                ),
                const Spacer(),
                _RoundBtn(
                  icon: Icons.play_arrow_rounded,
                  playing: isPlaying,
                  big: true,
                  color: focus,
                  onTap: () =>
                      ref.read(playerProvider.notifier).togglePlayPause(),
                ),
                const Spacer(),
                _PillBtn(
                  label: fmtSpeed(_speed),
                  icon: Icons.slow_motion_video_rounded,
                  active: _speed != 1.0,
                  accent: focus,
                  onTap: _cycleSpeed,
                ),
                const SizedBox(width: 8),
                _PillBtn(
                  label: '$_latencyMs ms',
                  icon: Icons.timer_outlined,
                  active: false,
                  accent: focus,
                  onTap: _editLatency,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            // Pad de marcação — conta no toque para BAIXO.
            GestureDetector(
              onTapDown: (_) => _stamp(),
              child: AnimatedBuilder(
                animation: _tapFx,
                builder: (context, child) {
                  final t = Curves.easeOutCubic.transform(_tapFx.value);
                  final press = _tapFx.isAnimating ? (1 - t) : 0.0;
                  return Transform.scale(
                    scale: 1 - press * 0.025,
                    child: Container(
                      height: 136,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(28),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            focus,
                            Color.lerp(focus, colors.surface, 0.35)!,
                          ],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: focus.withValues(alpha: 0.25 + press * 0.35),
                            blurRadius: 24 + press * 24,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: Stack(
                        children: [
                          // Onda do toque.
                          if (_tapFx.isAnimating)
                            Positioned.fill(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(28),
                                child: CustomPaint(
                                  painter: _RipplePainter(t, onFocus),
                                ),
                              ),
                            ),
                          child!,
                        ],
                      ),
                    ),
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 16,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        done
                            ? l10n.lyricsStudioReview.toUpperCase()
                            : l10n.lyricsStudioTap,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: onFocus.withValues(alpha: 0.7),
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.6,
                        ),
                      ),
                      const SizedBox(height: 6),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 260),
                        transitionBuilder: (c, a) => FadeTransition(
                          opacity: a,
                          child: SlideTransition(
                            position: Tween(
                              begin: const Offset(0, 0.25),
                              end: Offset.zero,
                            ).animate(a),
                            child: c,
                          ),
                        ),
                        child: Text(
                          nextText,
                          key: ValueKey(_idx),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: onFocus,
                            fontWeight: FontWeight.w800,
                            height: 1.2,
                          ),
                        ),
                      ),
                      if (after != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          '${l10n.lyricsStudioNext}: $after',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: onFocus.withValues(alpha: 0.6),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            // Ajuste fino da última marca.
            AnimatedSize(
              duration: const Duration(milliseconds: 240),
              child: _lastStamped < 0
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.xs),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            onPressed: () => _nudgeLast(-100),
                            icon: const Icon(Icons.chevron_left_rounded),
                            visualDensity: VisualDensity.compact,
                          ),
                          Text(
                            '${l10n.lyricsStudioNudge} · ${_stamps[_lastStamped] == null ? '--' : LyricLine(timestamp: _stamps[_lastStamped], text: '').formattedTimestamp}',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: colors.fadedText(0.6),
                              fontFeatures: const [
                                ui.FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => _nudgeLast(100),
                            icon: const Icon(Icons.chevron_right_rounded),
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _RowState { past, target, future }

class _StudioRow extends StatelessWidget {
  const _StudioRow({
    super.key,
    required this.text,
    required this.stamp,
    required this.state,
    required this.justStamped,
    required this.focus,
    required this.onTap,
    required this.onDoubleTap,
  });

  final String text;
  final Duration? stamp;
  final _RowState state;
  final bool justStamped;
  final Color focus;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final target = state == _RowState.target;
    final stampText = stamp == null
        ? '– : – –'
        : LyricLine(timestamp: stamp, text: '').formattedTimestamp;
    return InkWell(
      onTap: onTap,
      onDoubleTap: onDoubleTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: target ? focus.withValues(alpha: 0.12) : Colors.transparent,
          border: Border.all(
            color: target ? focus.withValues(alpha: 0.5) : Colors.transparent,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: 62,
              child: AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 300),
                style: theme.textTheme.labelMedium!.copyWith(
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                  fontWeight: justStamped ? FontWeight.w800 : FontWeight.w500,
                  color: stamp == null
                      ? colors.onSurface.withValues(alpha: 0.2)
                      : justStamped
                      ? focus
                      : focus.withValues(
                          alpha: state == _RowState.past ? 0.75 : 0.45,
                        ),
                ),
                child: Text(stampText),
              ),
            ),
            Expanded(
              child: AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutCubic,
                style: theme.textTheme.bodyLarge!.copyWith(
                  fontSize: target ? 19 : 15.5,
                  fontWeight: target ? FontWeight.w800 : FontWeight.w500,
                  height: 1.3,
                  color: target
                      ? colors.onSurface
                      : state == _RowState.past
                      ? colors.onSurface.withValues(alpha: 0.5)
                      : colors.onSurface.withValues(alpha: 0.32),
                ),
                child: Text(text),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Faixa de tempo: janela de ±4 s à volta da agulha, com a energia da
/// música em barras e as marcas como pinos que passam pela agulha.
class _TimeLane extends StatelessWidget {
  const _TimeLane({
    required this.clock,
    required this.stamps,
    required this.offsetMs,
    required this.focus,
    required this.base,
    required this.pulseAt,
  });

  final ValueListenable<Duration> clock;
  final List<Duration?> stamps;
  final int offsetMs;
  final Color focus;
  final Color base;
  final double Function(Duration)? pulseAt;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      width: double.infinity,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _TimeLanePainter(
            clock: clock,
            stamps: stamps,
            offsetMs: offsetMs,
            focus: focus,
            base: base,
            pulseAt: pulseAt,
          ),
        ),
      ),
    );
  }
}

class _TimeLanePainter extends CustomPainter {
  _TimeLanePainter({
    required this.clock,
    required this.stamps,
    required this.offsetMs,
    required this.focus,
    required this.base,
    required this.pulseAt,
  }) : super(repaint: clock);

  final ValueListenable<Duration> clock;
  final List<Duration?> stamps;
  final int offsetMs;
  final Color focus;
  final Color base;
  final double Function(Duration)? pulseAt;

  static const _windowMs = 4000;

  @override
  void paint(Canvas canvas, Size size) {
    final now = clock.value.inMilliseconds;
    final cx = size.width / 2;
    final pxPerMs = (size.width / 2) / _windowMs;
    final mid = size.height / 2;

    // Energia: barras a cada 80 ms.
    final bar = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.4;
    if (pulseAt != null) {
      final start = now - _windowMs - (now % 80);
      for (var t = start; t <= now + _windowMs; t += 80) {
        if (t < 0) continue;
        final x = cx + (t - now) * pxPerMs;
        final e = pulseAt!(Duration(milliseconds: t)).clamp(0.0, 1.0);
        final h = 3 + e * (size.height * 0.62);
        final edge = 1 - ((x - cx).abs() / cx).clamp(0.0, 1.0);
        bar.color = base.withValues(alpha: 0.05 + 0.18 * edge);
        canvas.drawLine(Offset(x, mid - h / 2), Offset(x, mid + h / 2), bar);
      }
    } else {
      bar.color = base.withValues(alpha: 0.1);
      canvas.drawLine(
        Offset(0, mid),
        Offset(size.width, mid),
        bar..strokeWidth = 1,
      );
    }

    // Marcas (tempo da letra → tempo da música).
    final pin = Paint()..color = focus;
    final stem = Paint()
      ..color = focus.withValues(alpha: 0.7)
      ..strokeWidth = 2;
    for (final s in stamps) {
      if (s == null) continue;
      final t = s.inMilliseconds - offsetMs;
      if ((t - now).abs() > _windowMs) continue;
      final x = cx + (t - now) * pxPerMs;
      canvas.drawLine(Offset(x, 8), Offset(x, size.height - 8), stem);
      canvas.drawCircle(Offset(x, 8), 3.5, pin);
    }

    // Agulha.
    final needle = Paint()
      ..color = base.withValues(alpha: 0.85)
      ..strokeWidth = 2;
    canvas.drawLine(Offset(cx, 2), Offset(cx, size.height - 2), needle);
    canvas.drawCircle(Offset(cx, size.height - 3), 3, Paint()..color = base);
  }

  @override
  bool shouldRepaint(_TimeLanePainter old) =>
      old.stamps != stamps ||
      old.focus != focus ||
      old.offsetMs != offsetMs ||
      old.pulseAt != pulseAt;
}

class _RipplePainter extends CustomPainter {
  _RipplePainter(this.t, this.color);
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.longestSide * (0.15 + t * 0.95);
    canvas.drawCircle(
      Offset(size.width * 0.5, size.height * 0.5),
      r,
      Paint()..color = color.withValues(alpha: 0.18 * (1 - t)),
    );
  }

  @override
  bool shouldRepaint(_RipplePainter old) => old.t != t;
}

class _RoundBtn extends StatelessWidget {
  const _RoundBtn({
    required this.icon,
    required this.onTap,
    this.big = false,
    this.color,
    this.tooltip,
    this.playing,
  });

  /// Não nulo: botão de play/pausa, com o morph em vez de [icon].
  final bool? playing;
  final IconData icon;
  final VoidCallback? onTap;
  final bool big;
  final Color? color;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final size = big ? 58.0 : 44.0;
    final fill = color ?? colors.onSurface.withValues(alpha: 0.07);
    final fg = color != null
        ? (ThemeData.estimateBrightnessForColor(color!) == Brightness.dark
              ? Colors.white
              : Colors.black)
        : colors.onSurface.withValues(alpha: onTap == null ? 0.25 : 0.85);
    final btn = Material(
      color: fill,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: playing == null
              ? Icon(icon, color: fg, size: big ? 30 : 22)
              : Center(
                  child: PlayPauseGlyph(
                    playing: playing!,
                    color: fg,
                    size: big ? 34 : 26,
                  ),
                ),
        ),
      ),
    );
    return tooltip == null ? btn : Tooltip(message: tooltip!, child: btn);
  }
}

class _PillBtn extends StatelessWidget {
  const _PillBtn({
    required this.label,
    required this.icon,
    required this.active,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool active;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: active
          ? accent.withValues(alpha: 0.18)
          : colors.onSurface.withValues(alpha: 0.07),
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 16,
                color: active
                    ? accent
                    : colors.onSurface.withValues(alpha: 0.7),
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: active
                      ? accent
                      : colors.onSurface.withValues(alpha: 0.8),
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
