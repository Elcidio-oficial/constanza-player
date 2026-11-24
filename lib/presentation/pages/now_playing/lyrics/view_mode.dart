// ignore_for_file: curly_braces_in_flow_control_structures, unused_element_parameter
part of '../now_playing_page.dart';

class _LyricsViewMode extends StatelessWidget {
  const _LyricsViewMode({
    required this.lines,
    required this.currentIndex,
    required this.style,
    required this.focusColor,
    required this.syncOffset,
    required this.clock,
    required this.progressOf,
    required this.pulseOf,
    required this.scroll,
    required this.baseFontSize,
    required this.colors,
    required this.onSeek,
    required this.onLongPress,
    required this.onUserScrollStart,
    required this.onUserScrollEnd,
    required this.keyFor,
    this.horizontalPadding = AppSpacing.lg,
    this.textAlign = TextAlign.left,
    this.translations,
    this.translationMode = TranslationMode.off,
  });

  /// Tradução de cada linha (mesma ordem de [lines]); null = sem tradução.
  final List<String?>? translations;
  final TranslationMode translationMode;

  String? _tr(int i) {
    final t = translations;
    if (t == null || translationMode == TranslationMode.off) return null;
    return i < t.length ? t[i] : null;
  }

  final List<LyricLine> lines;
  final int currentIndex;
  final LyricsStyle style;
  final Color focusColor;

  /// Ajuste de sincronização (positivo = letra mais cedo).
  final Duration syncOffset;

  /// Posição estimada a 60 fps — só a linha cantada e a pausa ouvem.
  final ValueListenable<Duration> clock;
  final double Function(Duration position) progressOf;
  final double Function(Duration position)? pulseOf;
  final ScrollController scroll;
  final double baseFontSize;
  final ColorScheme colors;
  final ValueChanged<Duration?> onSeek;
  final ValueChanged<int> onLongPress;
  final VoidCallback onUserScrollStart;
  final VoidCallback onUserScrollEnd;
  final GlobalKey Function(int idx) keyFor;
  final double horizontalPadding;
  final TextAlign textAlign;

  /// "Original e tradução": a tradução por baixo da linha, mais pequena,
  /// acesa na linha cantada e esbatida nas outras (como a própria letra).
  Widget _withTranslation(int i, Widget line) {
    if (translationMode != TranslationMode.both) return line;
    final t = _tr(i);
    if (t == null) return line;
    final current = i == currentIndex;
    return Column(
      crossAxisAlignment: textAlign == TextAlign.center
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.stretch,
      children: [
        line,
        const SizedBox(height: 4),
        AnimatedOpacity(
          duration: const Duration(milliseconds: 300),
          opacity: current ? 0.9 : 0.42,
          child: Text(
            t,
            textAlign: textAlign,
            style: TextStyle(
              fontSize: baseFontSize * 0.62,
              height: 1.3,
              fontWeight: FontWeight.w500,
              fontStyle: FontStyle.italic,
              color: current ? focusColor : colors.onSurface,
            ),
          ),
        ),
      ],
    );
  }

  /// Pausa a partir da qual aparece o indicador instrumental.
  static const _minGap = Duration(seconds: 7);

  /// Tempo que a linha fica "a ser cantada" antes de a pausa aparecer.
  static const _linger = Duration(milliseconds: 3500);

  /// Indicador da pausa depois da linha [i] (ou da introdução, se -1).
  Widget? _gapAfter(int i) {
    if (!style.showGaps) return null;
    final Duration from;
    final Duration? to;
    if (i < 0) {
      to = lines.isEmpty ? null : lines.first.timestamp;
      from = Duration.zero;
      if (to == null || to < const Duration(seconds: 5)) return null;
    } else {
      final cur = lines[i].timestamp;
      to = i + 1 < lines.length ? lines[i + 1].timestamp : null;
      if (cur == null || to == null || to - cur < _minGap) return null;
      from = cur + _linger;
    }
    return LyricsGapIndicator(
      clock: clock,
      // Tempos da letra → tempo da música (o ajuste adianta a letra).
      from: i < 0 ? from : from - syncOffset,
      to: to - syncOffset,
      color: focusColor,
      alignment: textAlign == TextAlign.center
          ? Alignment.center
          : Alignment.centerLeft,
    );
  }

  @override
  Widget build(BuildContext context) {
    // Padding suficiente para a primeira/última linha alcançarem o centro.
    // LayoutBuilder dá o height real do viewport (portrait ou landscape).
    return LayoutBuilder(
      builder: (context, constraints) {
        final centerPad = constraints.maxHeight / 2;
        final intro = _gapAfter(-1);

        return NotificationListener<ScrollNotification>(
          onNotification: (n) {
            // Só gestos do dedo (dragDetails != null) contam como "o
            // utilizador está a ver outra parte"; os scrolls do próprio
            // auto-foco não.
            if (n is ScrollStartNotification && n.dragDetails != null) {
              onUserScrollStart();
            } else if (n is ScrollUpdateNotification && n.dragDetails != null) {
              onUserScrollStart();
            } else if (n is ScrollEndNotification) {
              onUserScrollEnd();
            } else if (n is UserScrollNotification &&
                n.direction == ScrollDirection.idle) {
              onUserScrollEnd();
            }
            return false;
          },
          // ClipRect: o desfoque do movimento Foco não pode "sangrar" por
          // cima do mini-player. ShaderMask: as linhas desvanecem nas
          // pontas em vez de serem cortadas a seco.
          child: ClipRect(
            child: ShaderMask(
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
                stops: [0, 0.07, 0.9, 1],
              ).createShader(r),
              // Lista preguiçosa: só as linhas à vista (mais uma margem) existem.
              // Antes todas eram construídas — e, com Foco, desfocadas — a cada
              // troca de linha, o que travava letras longas. As linhas fora da
              // margem não têm context; _scrollToLine aproxima-se por saltos.
              child: ListView.builder(
                controller: scroll,
                physics: const BouncingScrollPhysics(),
                // Margem de uma tela: a próxima linha já existe quando chega a vez
                // dela, e o centrar é suave em vez de aos saltos.
                scrollCacheExtent: ScrollCacheExtent.pixels(
                  constraints.maxHeight,
                ),
                padding: EdgeInsets.only(
                  top: centerPad,
                  bottom: centerPad,
                  left: horizontalPadding,
                  right: horizontalPadding,
                ),
                itemCount: lines.length + (intro != null ? 1 : 0),
                itemBuilder: (context, item) {
                  if (intro != null && item == 0) return intro;
                  final i = intro != null ? item - 1 : item;
                  final line = GestureDetector(
                    key: keyFor(i),
                    behavior: HitTestBehavior.opaque,
                    onTap: lines[i].isSynced
                        ? () => onSeek(lines[i].timestamp)
                        : null,
                    onLongPress: () {
                      HapticFeedback.mediumImpact();
                      onLongPress(i);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: _withTranslation(
                        i,
                        LyricLineFx(
                          // "Só a tradução": a original fica onde não há.
                          text: translationMode == TranslationMode.only
                              ? (_tr(i) ?? lines[i].text)
                              : lines[i].text,
                          offset: currentIndex >= 0 ? i - currentIndex : null,
                          style: style,
                          baseColor: colors.onSurface,
                          focusColor: focusColor,
                          fontSize: baseFontSize,
                          textAlign: textAlign,
                          clock: i == currentIndex ? clock : null,
                          progressOf: progressOf,
                          pulseOf: pulseOf,
                        ),
                      ),
                    ),
                  );
                  // Só a pausa logo a seguir à linha cantada pode estar ativa.
                  final gap = i == currentIndex ? _gapAfter(i) : null;
                  if (gap == null) return line;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [line, gap],
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

// ============================================================
// LYRICS LANDSCAPE BODY — artwork+controles à esquerda, letras à direita
// ============================================================
