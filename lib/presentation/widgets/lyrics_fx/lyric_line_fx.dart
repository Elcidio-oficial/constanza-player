import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'lyrics_style.dart';

/// Uma linha de letra com o movimento e o efeito escolhidos.
///
/// [offset] é a distância com sinal até à linha cantada (0 = esta é a
/// cantada, negativo = já passou), ou null quando ainda nenhuma está ativa.
/// Só a linha cantada recebe [clock] — as outras não reconstroem por frame.
class LyricLineFx extends StatelessWidget {
  const LyricLineFx({
    super.key,
    required this.text,
    required this.offset,
    required this.style,
    required this.baseColor,
    required this.focusColor,
    required this.fontSize,
    this.textAlign = TextAlign.left,
    this.clock,
    this.progressOf,
    this.pulseOf,
  });

  final String text;
  final int? offset;
  final LyricsStyle style;

  /// Cor das linhas não cantadas (recebe alfa pela distância).
  final Color baseColor;
  final Color focusColor;
  final double fontSize;
  final TextAlign textAlign;
  final ValueListenable<Duration>? clock;

  /// Progresso (0–1) da linha cantada na posição dada.
  final double Function(Duration position)? progressOf;

  /// Energia da música (0–1) na posição dada — para o movimento Pulso.
  final double Function(Duration position)? pulseOf;

  bool get _current => offset == 0;
  int get _dist => (offset ?? 0).abs();
  LyricsMotion get _motion => style.motion;

  Duration get _dur => _motion == LyricsMotion.still
      ? Duration.zero
      : const Duration(milliseconds: 420);

  double get _alpha {
    if (_current) return 1;
    if (offset == null) return 0.5;
    final past = offset! < 0;
    switch (_motion) {
      case LyricsMotion.spotlight:
        // Palco às escuras: só a próxima linha se adivinha.
        if (past) return 0.05;
        return _dist == 1 ? 0.2 : 0.06;
      case LyricsMotion.wheel:
        return (0.62 - _dist * 0.18).clamp(0.04, 0.62);
      case LyricsMotion.reveal:
        // O que ainda não foi cantado está quase escondido — e desvela-se.
        return past
            ? (0.4 - _dist * 0.07).clamp(0.12, 0.4)
            : (0.14 - _dist * 0.03).clamp(0.05, 0.14);
      case LyricsMotion.focus:
        return past ? 0.42 : 0.55;
      case LyricsMotion.still:
        return past ? 0.35 : 0.5;
      default:
        return past
            ? (0.38 - _dist * 0.06).clamp(0.1, 0.38)
            : (0.52 - _dist * 0.07).clamp(0.14, 0.52);
    }
  }

  /// Movimentos que destacam pela fonte; os restantes usam transformações.
  bool get _growsFont => switch (_motion) {
    LyricsMotion.pop ||
    LyricsMotion.wheel ||
    LyricsMotion.pulse ||
    LyricsMotion.still => false,
    _ => true,
  };

  Alignment _anchor(BuildContext context) => textAlign == TextAlign.center
      ? Alignment.center
      : AlignmentDirectional.centerStart.resolve(Directionality.of(context));

  @override
  Widget build(BuildContext context) {
    final size = _current && _growsFont ? fontSize * 1.12 : fontSize;
    final textStyle = TextStyle(
      fontSize: size,
      height: 1.32,
      letterSpacing: _current ? -0.3 : -0.1,
      fontWeight: _current ? FontWeight.w800 : FontWeight.w600,
    );

    Widget child = _current
        ? _ActiveLineText(
            text: text,
            style: textStyle,
            effect: style.effect,
            focus: focusColor,
            dim: baseColor.withValues(alpha: 0.32),
            textAlign: textAlign,
            duration: _dur,
            clock: clock,
            progressOf: progressOf,
          )
        : AnimatedDefaultTextStyle(
            duration: _dur,
            curve: Curves.easeOutCubic,
            style: textStyle.copyWith(
              color: baseColor.withValues(alpha: _alpha),
            ),
            textAlign: textAlign,
            child: Text(text, textAlign: textAlign),
          );

    // Movimentos que AUMENTAM a linha (Saltar, Pulso): o texto quebra numa
    // largura já reduzida pela escala máxima, para que depois de crescer
    // continue dentro do ecrã em vez de sair pela direita.
    final maxScale = switch (_motion) {
      LyricsMotion.pop when _current => 1.2,
      LyricsMotion.pulse when _current => 1.2,
      _ => 1.0,
    };
    if (maxScale > 1) {
      final anchor = _anchor(context);
      // Cópia final: a closure abaixo não pode ler `child` depois de ele ser
      // reatribuído (apontaria para o próprio LayoutBuilder → recursão).
      final inner = child;
      child = LayoutBuilder(
        builder: (context, c) => Align(
          alignment: anchor,
          child: SizedBox(
            width: c.hasBoundedWidth ? c.maxWidth / maxScale : null,
            child: inner,
          ),
        ),
      );
    }

    return _wrapMotion(context, child);
  }

  Widget _wrapMotion(BuildContext context, Widget child) {
    final anchor = _anchor(context);
    final d = offset ?? 0;
    switch (_motion) {
      case LyricsMotion.smooth:
      case LyricsMotion.still:
        return child;

      case LyricsMotion.pop:
        // Mola a sério: a linha nova passa do tamanho e assenta; as outras
        // recuam visivelmente.
        return AnimatedScale(
          scale: offset == null ? 1 : (_current ? 1.2 : 0.88),
          duration: Duration(milliseconds: _current ? 900 : 450),
          curve: _current ? Curves.elasticOut : Curves.easeOutCubic,
          alignment: anchor,
          child: child,
        );

      case LyricsMotion.focus:
        // Profundidade de campo real: a vizinha já está desfocada.
        final sigma = offset == null ? 0.0 : math.min(1.2 + _dist * 2.4, 9.0);
        return TweenAnimationBuilder<double>(
          tween: Tween(end: sigma),
          duration: _dur,
          curve: Curves.easeOutCubic,
          child: child,
          builder: (_, s, c) => s < 0.05 || _current
              ? c!
              : ImageFiltered(
                  imageFilter: ui.ImageFilter.blur(sigmaX: s, sigmaY: s),
                  child: c,
                ),
        );

      case LyricsMotion.wheel:
        // A rotação anima pelo valor contínuo: quando a linha muda, todas
        // giram juntas em vez de saltarem para a posição nova.
        return TweenAnimationBuilder<double>(
          tween: Tween(end: d.clamp(-6, 6).toDouble()),
          duration: const Duration(milliseconds: 700),
          curve: Curves.easeOutCubic,
          child: child,
          builder: (_, v, c) => Transform(
            // Eixo no centro da linha: o cilindro gira em torno do texto.
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0022)
              ..rotateX(-v * 0.42)
              ..scaleByDouble(1 - v.abs() * 0.06, 1 - v.abs() * 0.06, 1, 1),
            child: c,
          ),
        );

      case LyricsMotion.cascade:
        // Escadaria diagonal: cada linha um degrau mais para o lado.
        final rtl = Directionality.of(context) == TextDirection.rtl;
        final x = textAlign == TextAlign.center || offset == null
            ? 0.0
            : math.min(_dist * 34.0, 136.0) * (rtl ? -1 : 1);
        return TweenAnimationBuilder<double>(
          tween: Tween(end: x),
          // Mais longe = chega mais tarde: o degrau "assenta" em sequência.
          duration: Duration(milliseconds: 420 + math.min(_dist, 6) * 90),
          curve: Curves.easeOutQuart,
          child: child,
          builder: (_, v, c) =>
              Transform.translate(offset: Offset(v, 0), child: c),
        );

      case LyricsMotion.tide:
        // As próximas linhas esperam lá em baixo, afastadas; quando chega a
        // sua vez sobem uma a uma, cada uma com mais atraso.
        final y = offset == null
            ? 0.0
            : d > 0
            ? math.min(d, 5) * 26.0
            : -math.min(-d, 3) * 6.0;
        return TweenAnimationBuilder<double>(
          tween: Tween(end: y),
          duration: Duration(milliseconds: 520 + math.min(d.abs(), 6) * 160),
          curve: Curves.easeOutCubic,
          child: child,
          builder: (_, v, c) =>
              Transform.translate(offset: Offset(0, v), child: c),
        );

      case LyricsMotion.spotlight:
        return AnimatedContainer(
          duration: const Duration(milliseconds: 700),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: RadialGradient(
              center: textAlign == TextAlign.center
                  ? Alignment.center
                  : const Alignment(-0.5, 0),
              radius: 1.2,
              colors: [
                focusColor.withValues(alpha: _current ? 0.32 : 0),
                focusColor.withValues(alpha: _current ? 0.08 : 0),
                focusColor.withValues(alpha: 0),
              ],
              stops: const [0, 0.55, 1],
            ),
          ),
          child: child,
        );

      case LyricsMotion.reveal:
        if (!_current) return child;
        return TweenAnimationBuilder<double>(
          key: ValueKey(text),
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 1100),
          curve: Curves.easeInOutCubic,
          child: child,
          builder: (_, v, c) {
            if (v >= 0.999) return c!;
            final masked = ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (r) => LinearGradient(
                colors: const [Colors.black, Colors.black, Colors.transparent],
                stops: [0, v * 1.1, math.min(v * 1.1 + 0.25, 1)],
              ).createShader(r),
              child: c,
            );
            final blur = (1 - v) * 9;
            return blur < 0.1
                ? masked
                : ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(
                      sigmaX: blur,
                      sigmaY: blur,
                    ),
                    child: masked,
                  );
          },
        );

      case LyricsMotion.pulse:
        if (!_current || clock == null) {
          return AnimatedScale(
            scale: offset == null ? 1 : 0.92,
            duration: _dur,
            alignment: anchor,
            child: child,
          );
        }
        return _PulseScale(
          clock: clock!,
          pulseOf: pulseOf,
          alignment: anchor,
          child: child,
        );
    }
  }
}

// ============================================================
// Linha cantada — efeitos do texto
// ============================================================

class _ActiveLineText extends StatelessWidget {
  const _ActiveLineText({
    required this.text,
    required this.style,
    required this.effect,
    required this.focus,
    required this.dim,
    required this.textAlign,
    required this.duration,
    required this.clock,
    required this.progressOf,
  });

  final String text;
  final TextStyle style;
  final LyricsEffect effect;
  final Color focus;
  final Color dim;
  final TextAlign textAlign;
  final Duration duration;
  final ValueListenable<Duration>? clock;
  final double Function(Duration)? progressOf;

  @override
  Widget build(BuildContext context) {
    final clock = this.clock;
    // Sem relógio (pré-visualização estática): cor de foco simples.
    if (clock == null || effect == LyricsEffect.solid) {
      return _plain(focus);
    }
    switch (effect) {
      case LyricsEffect.solid:
        return _plain(focus);
      case LyricsEffect.karaoke:
        return ValueListenableBuilder<Duration>(
          valueListenable: clock,
          builder: (_, pos, _) => _KaraokeText(
            text: text,
            style: style,
            textAlign: textAlign,
            progress: progressOf?.call(pos) ?? 0,
            filled: focus,
            unfilled: dim,
          ),
        );
      case LyricsEffect.words:
        return ValueListenableBuilder<Duration>(
          valueListenable: clock,
          builder: (_, pos, _) => _WordsText(
            text: text,
            style: style,
            textAlign: textAlign,
            progress: progressOf?.call(pos) ?? 0,
            lit: focus,
            unlit: dim,
          ),
        );
      case LyricsEffect.glow:
        return ValueListenableBuilder<Duration>(
          valueListenable: clock,
          child: null,
          builder: (_, pos, _) {
            // Respiração lenta (2,6 s) — viva sem distrair.
            final b =
                0.5 + 0.5 * math.sin(pos.inMilliseconds / 2600 * 2 * math.pi);
            return Text(
              text,
              textAlign: textAlign,
              style: style.copyWith(
                color: focus,
                shadows: [
                  Shadow(
                    color: focus.withValues(alpha: 0.35 + 0.3 * b),
                    blurRadius: 10 + 12 * b,
                  ),
                  Shadow(color: focus.withValues(alpha: 0.18), blurRadius: 34),
                ],
              ),
            );
          },
        );
      case LyricsEffect.shimmer:
        final sheen = Color.lerp(focus, Colors.white, 0.7)!;
        return ValueListenableBuilder<Duration>(
          valueListenable: clock,
          child: _plain(Colors.white, animate: false),
          builder: (_, pos, child) {
            // Passagem de 1,1 s a cada 2,2 s; o resto do ciclo em repouso.
            final cycle = (pos.inMilliseconds % 2200) / 1100;
            final slide = cycle > 1 ? 2.0 : cycle * 2.6 - 1.3;
            return ShaderMask(
              blendMode: BlendMode.srcIn,
              shaderCallback: (r) => LinearGradient(
                colors: [focus, focus, sheen, focus, focus],
                stops: const [0, 0.3, 0.5, 0.7, 1],
                transform: _SlideGradient(slide),
              ).createShader(r),
              child: child,
            );
          },
        );
    }
  }

  Widget _plain(Color color, {bool animate = true}) => AnimatedDefaultTextStyle(
    duration: animate ? duration : Duration.zero,
    curve: Curves.easeOutCubic,
    style: style.copyWith(color: color),
    textAlign: textAlign,
    child: Text(text, textAlign: textAlign),
  );
}

class _SlideGradient extends GradientTransform {
  const _SlideGradient(this.percent);
  final double percent;

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) =>
      Matrix4.translationValues(bounds.width * percent, 0, 0);
}

/// Karaoke que enche LINHA VISUAL a linha visual: com o texto quebrado em
/// duas linhas, a primeira enche toda antes de a segunda começar (um
/// gradiente horizontal único encheria as duas ao mesmo tempo).
class _KaraokeText extends StatelessWidget {
  const _KaraokeText({
    required this.text,
    required this.style,
    required this.textAlign,
    required this.progress,
    required this.filled,
    required this.unfilled,
  });

  final String text;
  final TextStyle style;
  final TextAlign textAlign;
  final double progress;
  final Color filled;
  final Color unfilled;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final dir = Directionality.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Medir com o MESMO estilo efetivo do Text (fonte do tema herdada);
        // só com `style` media-se noutra fonte e o preenchimento parava
        // antes do fim de cada linha.
        final metrics = _KaraokeMetrics.of(
          text: text,
          style: DefaultTextStyle.of(context).style.merge(style),
          textAlign: textAlign,
          dir: dir,
          scaler: scaler,
          maxWidth: constraints.maxWidth,
        );
        return Stack(
          children: [
            Text(
              text,
              textAlign: textAlign,
              style: style.copyWith(color: unfilled),
            ),
            ClipPath(
              clipper: _LineFillClipper(
                metrics,
                progress,
                dir == TextDirection.rtl,
              ),
              child: Text(
                text,
                textAlign: textAlign,
                style: style.copyWith(
                  color: filled,
                  shadows: [
                    Shadow(
                      color: filled.withValues(alpha: 0.35),
                      blurRadius: 14,
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Medidas das linhas visuais da frase cantada. O karaoke reconstrói a cada
/// frame (60×/s); medir o texto de novo em cada um era o grosso do custo.
/// Guarda só a última frase — é a única que muda de progresso.
abstract final class _KaraokeMetrics {
  static Object? _key;
  static List<ui.LineMetrics> _value = const [];

  static List<ui.LineMetrics> of({
    required String text,
    required TextStyle style,
    required TextAlign textAlign,
    required TextDirection dir,
    required TextScaler scaler,
    required double maxWidth,
  }) {
    final key = Object.hash(text, style, textAlign, dir, scaler, maxWidth);
    if (key == _key) return _value;
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textAlign: textAlign,
      textDirection: dir,
      textScaler: scaler,
    )..layout(maxWidth: maxWidth);
    _value = painter.computeLineMetrics();
    painter.dispose();
    _key = key;
    return _value;
  }
}

class _LineFillClipper extends CustomClipper<Path> {
  _LineFillClipper(this.lines, this.progress, this.rtl);
  final List<ui.LineMetrics> lines;
  final double progress;
  final bool rtl;

  @override
  Path getClip(Size size) {
    final path = Path();
    final total = lines.fold<double>(0, (s, l) => s + l.width);
    var remaining = total * progress;
    for (final l in lines) {
      final top = l.baseline - l.ascent;
      final w = remaining.clamp(0.0, l.width);
      if (w > 0) {
        // Margem generosa para não cortar a sombra nem os acentos.
        final left = rtl ? l.left + l.width - w : l.left;
        path.addRect(Rect.fromLTWH(left - 2, top - 6, w + 2, l.height + 12));
      }
      remaining -= l.width;
    }
    return path;
  }

  @override
  bool shouldReclip(_LineFillClipper old) =>
      old.progress != progress || old.lines != lines;
}

/// Palavras que acendem uma a uma (pesadas pelo comprimento), subindo
/// ligeiramente ao acender. Mantém a quebra de linha natural do texto.
class _WordsText extends StatelessWidget {
  const _WordsText({
    required this.text,
    required this.style,
    required this.textAlign,
    required this.progress,
    required this.lit,
    required this.unlit,
  });

  final String text;
  final TextStyle style;
  final TextAlign textAlign;
  final double progress;
  final Color lit;
  final Color unlit;

  @override
  Widget build(BuildContext context) {
    final words = text
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    final total = words.fold<int>(0, (s, w) => s + w.length + 1);
    // Ligeiramente adiantado: a palavra acende ao começar, não ao acabar.
    final head = (progress * 1.08) * total;
    final lift = (style.fontSize ?? 20) * 0.14;
    var start = 0;
    final spans = <InlineSpan>[];
    for (var i = 0; i < words.length; i++) {
      final w = words[i];
      final len = w.length + 1;
      final t = Curves.easeOutCubic.transform(
        ((head - start) / len).clamp(0.0, 1.0),
      );
      start += len;
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: Transform.translate(
            offset: Offset(0, (1 - t) * lift),
            child: Text(
              w,
              style: style.copyWith(
                color: Color.lerp(unlit, lit, t),
                shadows: t > 0.6
                    ? [
                        Shadow(
                          color: lit.withValues(alpha: 0.3 * t),
                          blurRadius: 12,
                        ),
                      ]
                    : null,
              ),
            ),
          ),
        ),
      );
      if (i < words.length - 1) spans.add(TextSpan(text: ' ', style: style));
    }
    return Text.rich(TextSpan(children: spans), textAlign: textAlign);
  }
}

/// Escala da linha cantada guiada pela energia da música (com suavização
/// de ataque rápido / queda lenta, como um VU).
class _PulseScale extends StatefulWidget {
  const _PulseScale({
    required this.clock,
    required this.pulseOf,
    required this.alignment,
    required this.child,
  });

  final ValueListenable<Duration> clock;
  final double Function(Duration)? pulseOf;
  final Alignment alignment;
  final Widget child;

  @override
  State<_PulseScale> createState() => _PulseScaleState();
}

class _PulseScaleState extends State<_PulseScale> {
  double _level = 0;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Duration>(
      valueListenable: widget.clock,
      child: widget.child,
      builder: (_, pos, child) {
        final raw = widget.pulseOf?.call(pos);
        // Sem análise de áudio: respiração suave a ~72 bpm.
        final target =
            raw ??
            (0.5 + 0.5 * math.sin(pos.inMilliseconds / 833 * 2 * math.pi)) *
                0.5;
        _level += (target - _level) * (target > _level ? 0.55 : 0.12);
        return Transform.scale(
          scale: 1.04 + _level * 0.16,
          alignment: widget.alignment,
          child: child,
        );
      },
    );
  }
}

// ============================================================
// Pausa instrumental
// ============================================================

/// Três pontos que respiram e enchem até à próxima linha, nas pausas longas.
/// Fica com altura zero fora da pausa (animado), por isso pode morar na lista.
class LyricsGapIndicator extends StatelessWidget {
  const LyricsGapIndicator({
    super.key,
    required this.clock,
    required this.from,
    required this.to,
    required this.color,
    this.alignment = Alignment.centerLeft,
  });

  final ValueListenable<Duration> clock;
  final Duration from;
  final Duration to;
  final Color color;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Duration>(
      valueListenable: clock,
      builder: (_, pos, _) {
        final visible =
            pos >= from && pos < to - const Duration(milliseconds: 250);
        final p = visible
            ? ((pos - from).inMilliseconds / (to - from).inMilliseconds).clamp(
                0.0,
                1.0,
              )
            : 0.0;
        final breath =
            0.5 + 0.5 * math.sin(pos.inMilliseconds / 1100 * 2 * math.pi);
        return AnimatedSize(
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 300),
            opacity: visible ? 1 : 0,
            child: visible
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Align(
                      alignment: alignment,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < 3; i++)
                            _dot((p * 3 - i).clamp(0.0, 1.0), breath, i),
                        ],
                      ),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        );
      },
    );
  }

  Widget _dot(double fill, double breath, int i) {
    // Cada ponto respira com um ligeiro desfasamento — parece vivo, não um GIF.
    final b = 0.5 + 0.5 * math.sin((breath * math.pi * 2) + i * 0.9);
    final size = 9.0 + 3.0 * b * (fill > 0 && fill < 1 ? 1 : 0.4);
    return Container(
      width: size,
      height: size,
      margin: const EdgeInsets.symmetric(horizontal: 5),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Color.lerp(color.withValues(alpha: 0.18), color, fill),
        boxShadow: fill >= 1
            ? [BoxShadow(color: color.withValues(alpha: 0.4), blurRadius: 10)]
            : null,
      ),
    );
  }
}
