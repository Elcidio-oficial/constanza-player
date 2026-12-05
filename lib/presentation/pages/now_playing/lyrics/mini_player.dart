// ignore_for_file: curly_braces_in_flow_control_structures, unused_element_parameter
part of '../now_playing_page.dart';

/// Controlos no fundo do ecrã de letras. A pega no topo recolhe-os
/// (toque ou deslizar para baixo) e deixa só uma linha de progresso, para a
/// letra ocupar o ecrã todo; tocar ou deslizar para cima volta a mostrá-los.
/// A escolha fica guardada.
class _LyricsMiniPlayer extends ConsumerStatefulWidget {
  const _LyricsMiniPlayer();

  static const collapsedKey = 'lyrics_controls_collapsed_v1';

  @override
  ConsumerState<_LyricsMiniPlayer> createState() => _LyricsMiniPlayerState();
}

class _LyricsMiniPlayerState extends ConsumerState<_LyricsMiniPlayer>
    with SingleTickerProviderStateMixin {
  bool _collapsed = false;

  /// 1 = controlos visíveis, 0 = recolhidos.
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
    value: 1,
  );

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      final v = p.getBool(_LyricsMiniPlayer.collapsedKey) ?? false;
      if (mounted && v != _collapsed) {
        setState(() => _collapsed = v);
        // Valor guardado: aplica sem animar, ao abrir o ecrã.
        _anim.value = v ? 0 : 1;
      }
    });
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  void _setCollapsed(bool v) {
    if (v == _collapsed) return;
    HapticFeedback.selectionClick();
    setState(() => _collapsed = v);
    v ? _anim.reverse() : _anim.forward();
    SharedPreferences.getInstance().then(
      (p) => p.setBool(_LyricsMiniPlayer.collapsedKey, v),
    );
  }

  @override
  Widget build(BuildContext context) {
    final song = ref.watch(playerProvider.select((s) => s.currentSong));
    if (song == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;

    final handle = Semantics(
      button: true,
      label: _collapsed
          ? MaterialLocalizations.of(context).expandedIconTapHint
          : MaterialLocalizations.of(context).collapsedIconTapHint,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _setCollapsed(!_collapsed),
        child: SizedBox(
          width: 96,
          height: 22,
          child: Center(
            // A pega gira como uma seta: ⌄ com os controlos à vista,
            // ⌃ quando recolhidos.
            child: AnimatedBuilder(
              animation: _anim,
              builder: (context, _) => CustomPaint(
                size: const Size(40, 8),
                painter: _HandlePainter(
                  1 - Curves.fastOutSlowIn.transform(_anim.value),
                  scheme.onSurface.withValues(alpha: 0.45),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    // Tudo lido aqui (ref.watch só vale durante o build); a animação só
    // revela e desliza estas duas peças.
    final pos = ref.watch(playerProvider.select((s) => s.position));
    final dur = ref.watch(playerProvider.select((s) => s.duration));
    final accent = ref.watch(artworkPaletteProvider)?.vibrant ?? scheme.primary;
    final p = dur.inMilliseconds <= 0
        ? 0.0
        : (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0);
    final controls = _controls(context, song);
    final line = SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          0,
          AppSpacing.lg,
          AppSpacing.xs,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: LinearProgressIndicator(
            value: p,
            minHeight: 2,
            color: accent,
            backgroundColor: scheme.onSurface.withValues(alpha: 0.12),
          ),
        ),
      ),
    );

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v > 200) _setCollapsed(true);
        if (v < -200) _setCollapsed(false);
      },
      child: AnimatedBuilder(
        animation: _anim,
        builder: (context, _) {
          final t = Curves.fastOutSlowIn.transform(_anim.value);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              handle,
              // Controlos: a altura abre/fecha e o bloco desliza para baixo
              // ao sair, de baixo para cima ao entrar.
              if (t > 0)
                ClipRect(
                  child: Align(
                    alignment: Alignment.topCenter,
                    heightFactor: t,
                    child: Transform.translate(
                      offset: Offset(0, (1 - t) * 48),
                      child: controls,
                    ),
                  ),
                ),
              // Linha de progresso: só aparece quando os controlos saem.
              if (t < 1)
                ClipRect(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    heightFactor: 1 - t,
                    child: line,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _controls(BuildContext context, Song song) {
    final isPlaying = ref.watch(playerProvider.select((s) => s.isPlaying));
    final position = ref.watch(playerProvider.select((s) => s.position));
    final duration = ref.watch(playerProvider.select((s) => s.duration));
    final shuffleOn = ref.watch(playerProvider.select((s) => s.shuffleEnabled));
    final palette = ref.watch(artworkPaletteProvider);
    final isFavorite = ref.watch(
      libraryProvider.select(
        (s) => s.songs.any((x) => x.id == song.id && x.isFavorite),
      ),
    );

    final accent = palette?.vibrant ?? Theme.of(context).colorScheme.primary;
    final durMs = duration.inMilliseconds.clamp(1, 1 << 30);
    final progress = (position.inMilliseconds / durMs).clamp(0.0, 1.0);
    final remaining = duration - position;

    String fmt(Duration d) {
      final m = d.inMinutes;
      final s = d.inSeconds.remainder(60);
      return '$m:${s.toString().padLeft(2, '0')}';
    }

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.xs,
          AppSpacing.md,
          AppSpacing.xs,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // ── Linha 1: título/artista + favorito ──
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurface,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.1,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.fadedText(0.55),
                          fontSize: 12,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                _MiniIconBtn(
                  icon: isFavorite
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  color: isFavorite
                      ? accent
                      : Theme.of(
                          context,
                        ).colorScheme.onSurface.withValues(alpha: 0.75),
                  size: 22,
                  onTap: () =>
                      ref.read(playerProvider.notifier).toggleFavorite(),
                ),
              ],
            ),
            const SizedBox(height: 6),
            // ── Linha 2: slider fino ──
            SliderTheme(
              data: SliderThemeData(
                trackHeight: 3,
                activeTrackColor: accent,
                inactiveTrackColor: Theme.of(
                  context,
                ).colorScheme.onSurface.withValues(alpha: 0.15),
                thumbColor: accent,
                overlayColor: accent.withValues(alpha: 0.15),
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
              ),
              child: Slider(
                value: progress,
                onChanged: (v) {
                  if (duration.inMilliseconds > 0) {
                    ref
                        .read(playerProvider.notifier)
                        .seek(
                          Duration(
                            milliseconds: (v * duration.inMilliseconds).round(),
                          ),
                        );
                  }
                },
              ),
            ),
            // ── Linha 3: tempos ──
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    fmt(position),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.fadedText(0.55),
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    '-${fmt(remaining.isNegative ? Duration.zero : remaining)}',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.fadedText(0.55),
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            // ── Linha 4: transport ──
            _LyricsTransport(
              shuffleOn: shuffleOn,
              isPlaying: isPlaying,
              accent: accent,
              trailing: _MiniIconBtn(
                icon: Icons.graphic_eq_rounded,
                color: Theme.of(
                  context,
                ).colorScheme.onSurface.withValues(alpha: 0.75),
                size: 22,
                onTap: () {
                  HapticFeedback.selectionClick();
                  Navigator.of(context).pop();
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniIconBtn extends StatelessWidget {
  const _MiniIconBtn({
    required this.icon,
    required this.color,
    required this.onTap,
    this.size = 24,
    this.nudge,
    this.spin,
    this.trigger,
  });
  final IconData icon;
  final Color color;
  final VoidCallback onTap;
  final double size;

  /// -1 anterior, 1 seguinte: a seta desliza ao tocar.
  final double? nudge;

  /// Volta do ícone quando [trigger] muda (aleatório).
  final IconSpin? spin;
  final Object? trigger;

  @override
  Widget build(BuildContext context) {
    final glyph = spin == null
        ? Icon(icon, color: color, size: size)
        : SpinIcon(
            icon: icon,
            color: color,
            size: size,
            spin: spin!,
            trigger: trigger,
          );
    final btn = InkResponse(
      onTap: onTap,
      radius: 24,
      child: Padding(padding: const EdgeInsets.all(6), child: glyph),
    );
    return nudge == null ? btn : TapNudge(dir: nudge!, child: btn);
  }
}

/// Linha de transporte das letras: aleatório, anterior, play/pausa, seguinte
/// e um botão final. Anterior/play/seguinte seguem o estilo de controlos
/// escolhido nas definições, como no ecrã A tocar.
class _LyricsTransport extends ConsumerWidget {
  const _LyricsTransport({
    required this.shuffleOn,
    required this.isPlaying,
    required this.accent,
    required this.trailing,
  });

  final bool shuffleOn;
  final bool isPlaying;
  final Color accent;
  final Widget trailing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = ref.watch(controlStyleProvider);
    final scheme = Theme.of(context).colorScheme;
    final cc = ControlColors.of(accent, scheme.onSurface);
    final n = ref.read(playerProvider.notifier);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _MiniIconBtn(
          icon: Icons.shuffle_rounded,
          color: shuffleOn ? accent : scheme.onSurface.withValues(alpha: 0.75),
          size: 22,
          spin: IconSpin.flip,
          trigger: shuffleOn,
          onTap: n.toggleShuffle,
        ),
        StyledControlButton(
          style: style,
          glyph: ControlGlyph.previous,
          colors: cc,
          size: 44,
          onTap: n.previous,
        ),
        StyledControlButton(
          style: style,
          glyph: isPlaying ? ControlGlyph.pause : ControlGlyph.play,
          colors: cc,
          size: 58,
          onTap: n.togglePlayPause,
        ),
        StyledControlButton(
          style: style,
          glyph: ControlGlyph.next,
          colors: cc,
          size: 44,
          onTap: n.next,
        ),
        trailing,
      ],
    );
  }
}

/// Seta achatada da pega: [t] = 0 aponta para baixo (⌄), 1 para cima (⌃).
class _HandlePainter extends CustomPainter {
  const _HandlePainter(this.t, this.color);
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    // Extremos descem e o vértice sobe: ⌄ → traço reto → ⌃.
    final path = Path()
      ..moveTo(0, h * t)
      ..lineTo(w / 2, h * (1 - t))
      ..lineTo(w, h * t);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_HandlePainter old) => old.t != t || old.color != color;
}

// ============================================================
// VIEW MODE — Spotify-premium: linha atual centralizada, bold,
// linhas anteriores sobem com fade, tap-to-seek
// ============================================================
