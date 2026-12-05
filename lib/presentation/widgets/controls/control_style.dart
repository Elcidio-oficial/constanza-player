import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Estilos dos botões de reprodução (anterior, play/pausa, seguinte).
///
/// A ordem é guardada como índice (preferências e widgets): acrescentar
/// sempre no fim, nunca reordenar.
enum ControlStyle {
  classic,
  outline,
  solid,
  squircle,
  capsule,
  vinyl,
  hifi,
  ring,
  pixel,
  sketch,

  /// Só os glifos, sem fundo: play grande e setas duplas nos lados.
  glyph,
}

enum ControlGlyph { play, pause, previous, next }

/// Cores com que um estilo é desenhado.
@immutable
class ControlColors {
  const ControlColors({
    required this.accent,
    required this.onAccent,
    required this.ink,
  });

  /// Cor de destaque (botão principal).
  final Color accent;

  /// Ícone sobre a cor de destaque.
  final Color onAccent;

  /// Ícones e traços sobre o fundo (anterior/seguinte, contornos).
  final Color ink;

  static ControlColors of(Color accent, Color ink) => ControlColors(
    accent: accent,
    // 0.179 = ponto em que preto e branco têm o mesmo contraste WCAG.
    onAccent: accent.computeLuminance() > 0.179 ? Colors.black : Colors.white,
    ink: ink,
  );
}

/// Desenha um botão de controlo num estilo. Uma única fonte para a app e
/// para as imagens enviadas aos widgets do ecrã inicial.
class ControlPainter extends CustomPainter {
  const ControlPainter({
    required this.style,
    required this.glyph,
    required this.colors,
    this.morph,
  });

  final ControlStyle style;
  final ControlGlyph glyph;
  final ControlColors colors;

  /// Só para play/pausa: 0 = triângulo, 1 = barras. Nulo usa [glyph] tal
  /// como está, sem transição.
  final double? morph;

  bool get _main => glyph == ControlGlyph.play || glyph == ControlGlyph.pause;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final c = size.center(Offset.zero);
    canvas.save();
    canvas.translate(c.dx - s / 2, c.dy - s / 2);
    switch (style) {
      case ControlStyle.classic:
        _classic(canvas, s);
      case ControlStyle.outline:
        _outline(canvas, s);
      case ControlStyle.solid:
        _solid(canvas, s);
      case ControlStyle.squircle:
        _squircle(canvas, s);
      case ControlStyle.capsule:
        _capsule(canvas, s);
      case ControlStyle.vinyl:
        _vinyl(canvas, s);
      case ControlStyle.hifi:
        _hifi(canvas, s);
      case ControlStyle.ring:
        _ring(canvas, s);
      case ControlStyle.pixel:
        _pixel(canvas, s);
      case ControlStyle.sketch:
        _sketch(canvas, s);
      case ControlStyle.glyph:
        _glyph(canvas, s);
    }
    canvas.restore();
  }

  // ── Glifos ──────────────────────────────────────────────────────

  /// Caminho do glifo dentro de um quadrado de lado [g] centrado em [c].
  static Path glyphPath(ControlGlyph glyph, Offset c, double g) {
    final h = g / 2;
    switch (glyph) {
      case ControlGlyph.play:
        // Ligeiramente à direita: o centro ótico de um triângulo.
        final x = c.dx + g * 0.06;
        return Path()
          ..moveTo(x - h * 0.78, c.dy - h)
          ..lineTo(x + h * 0.95, c.dy)
          ..lineTo(x - h * 0.78, c.dy + h)
          ..close();
      case ControlGlyph.pause:
        final w = g * 0.26;
        return Path()
          ..addRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(c.dx - h * 0.78, c.dy - h, w, g),
              Radius.circular(w * 0.3),
            ),
          )
          ..addRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(c.dx + h * 0.78 - w, c.dy - h, w, g),
              Radius.circular(w * 0.3),
            ),
          );
      case ControlGlyph.next:
      case ControlGlyph.previous:
        final dir = glyph == ControlGlyph.next ? 1.0 : -1.0;
        final bar = g * 0.16;
        final p = Path()
          ..moveTo(c.dx - dir * h * 0.85, c.dy - h * 0.85)
          ..lineTo(c.dx + dir * h * 0.45, c.dy)
          ..lineTo(c.dx - dir * h * 0.85, c.dy + h * 0.85)
          ..close();
        final bx = dir > 0 ? c.dx + h * 0.55 : c.dx - h * 0.55 - bar;
        p.addRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(bx, c.dy - h * 0.85, bar, g * 0.85),
            Radius.circular(bar * 0.4),
          ),
        );
        return p;
    }
  }

  /// Triângulo → barras: cada metade do triângulo vira uma barra, pontos
  /// a pontos (como o play/pausa do gist de ozgurg).
  static Path morphPath(Offset c, double g, double t) {
    final h = g / 2;
    final x = c.dx + g * 0.06;
    final w = g * 0.26;
    final top = c.dy - h;
    final bot = c.dy + h;
    final l = x - h * 0.78;
    final tip = x + h * 0.95;
    final xs = (l + tip) / 2;
    // Cada forma: TL, TR, BR, BL.
    final play = [
      [
        Offset(l, top),
        Offset(xs, c.dy - h / 2),
        Offset(xs, c.dy + h / 2),
        Offset(l, bot),
      ],
      [
        Offset(xs, c.dy - h / 2),
        Offset(tip, c.dy),
        Offset(tip, c.dy),
        Offset(xs, c.dy + h / 2),
      ],
    ];
    final bl = c.dx - h * 0.78;
    final br = c.dx + h * 0.78 - w;
    final pause = [
      [
        Offset(bl, top),
        Offset(bl + w, top),
        Offset(bl + w, bot),
        Offset(bl, bot),
      ],
      [
        Offset(br, top),
        Offset(br + w, top),
        Offset(br + w, bot),
        Offset(br, bot),
      ],
    ];
    final path = Path();
    for (var i = 0; i < 2; i++) {
      final pts = [
        for (var k = 0; k < 4; k++) Offset.lerp(play[i][k], pause[i][k], t)!,
      ];
      path
        ..moveTo(pts[0].dx, pts[0].dy)
        ..lineTo(pts[1].dx, pts[1].dy)
        ..lineTo(pts[2].dx, pts[2].dy)
        ..lineTo(pts[3].dx, pts[3].dy)
        ..close();
    }
    return path;
  }

  Path _path(Offset c, double g) {
    final m = morph;
    if (m != null && _main) return morphPath(c, g, m);
    return glyphPath(glyph, c, g);
  }

  void _fillGlyph(Canvas cv, Offset c, double g, Color color) {
    cv.drawPath(
      _path(c, g),
      Paint()
        ..color = color
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );
    // Traço da mesma cor arredonda as pontas dos triângulos.
    cv.drawPath(
      _path(c, g),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = g * 0.08
        ..strokeJoin = StrokeJoin.round,
    );
  }

  void _strokeGlyph(Canvas cv, Offset c, double g, Color color, double w) {
    cv.drawPath(
      _path(c, g),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
  }

  // ── Estilos ─────────────────────────────────────────────────────

  /// Círculo de destaque no principal; laterais só com o glifo.
  void _classic(Canvas cv, double s) {
    final c = Offset(s / 2, s / 2);
    if (_main) {
      cv.drawCircle(c, s * 0.48, Paint()..color = colors.accent);
      _fillGlyph(cv, c, s * 0.36, colors.onAccent);
    } else {
      _fillGlyph(cv, c, s * 0.42, colors.ink);
    }
  }

  /// Só linhas finas — o botão é um anel, o glifo é desenhado a traço.
  void _outline(Canvas cv, double s) {
    final c = Offset(s / 2, s / 2);
    final w = s * 0.035;
    if (_main) {
      cv.drawCircle(
        c,
        s * 0.47,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w
          ..color = colors.ink,
      );
    }
    _strokeGlyph(cv, c, s * (_main ? 0.34 : 0.4), colors.ink, w);
  }

  /// Todos em círculo cheio: principal na cor de destaque, laterais suaves.
  void _solid(Canvas cv, double s) {
    final c = Offset(s / 2, s / 2);
    if (_main) {
      cv.drawCircle(c, s * 0.48, Paint()..color = colors.accent);
      _fillGlyph(cv, c, s * 0.36, colors.onAccent);
    } else {
      cv.drawCircle(
        c,
        s * 0.42,
        Paint()..color = colors.ink.withValues(alpha: 0.12),
      );
      _fillGlyph(cv, c, s * 0.3, colors.ink);
    }
  }

  /// Quadrados de cantos contínuos, como um ícone de app.
  void _squircle(Canvas cv, double s) {
    final c = Offset(s / 2, s / 2);
    final side = _main ? s * 0.92 : s * 0.72;
    final r = RRect.fromRectAndRadius(
      Rect.fromCenter(center: c, width: side, height: side),
      Radius.circular(side * 0.32),
    );
    if (_main) {
      cv.drawRRect(r, Paint()..color = colors.accent);
      _fillGlyph(cv, c, s * 0.34, colors.onAccent);
    } else {
      cv.drawRRect(
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = s * 0.03
          ..color = colors.ink.withValues(alpha: 0.35),
      );
      _fillGlyph(cv, c, s * 0.3, colors.ink);
    }
  }

  /// Cápsula horizontal no principal; laterais em cápsulas estreitas.
  void _capsule(Canvas cv, double s) {
    final c = Offset(s / 2, s / 2);
    final w = s * (_main ? 0.98 : 0.8);
    final h = s * (_main ? 0.62 : 0.5);
    final r = RRect.fromRectAndRadius(
      Rect.fromCenter(center: c, width: w, height: h),
      Radius.circular(h / 2),
    );
    if (_main) {
      cv.drawRRect(r, Paint()..color = colors.accent);
      _fillGlyph(cv, c, h * 0.5, colors.onAccent);
    } else {
      cv.drawRRect(r, Paint()..color = colors.ink.withValues(alpha: 0.1));
      _fillGlyph(cv, c, h * 0.5, colors.ink);
    }
  }

  /// O principal é um disco de vinil com o selo na cor de destaque;
  /// laterais são setas duplas, como num leitor de cassetes.
  void _vinyl(Canvas cv, double s) {
    final c = Offset(s / 2, s / 2);
    if (_main) {
      final r = s * 0.48;
      cv.drawCircle(c, r, Paint()..color = const Color(0xFF141414));
      final groove = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.6, s * 0.006);
      for (var rr = r * 0.48; rr < r * 0.96; rr += s * 0.028) {
        groove.color = Colors.white.withValues(alpha: 0.09);
        cv.drawCircle(c, rr, groove);
      }
      cv.drawArc(
        Rect.fromCircle(center: c, radius: r * 0.82),
        -2.4,
        0.9,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.22
          ..color = Colors.white.withValues(alpha: 0.07),
      );
      cv.drawCircle(c, r * 0.44, Paint()..color = colors.accent);
      _fillGlyph(cv, c, r * 0.36, colors.onAccent);
    } else {
      final g = s * 0.22;
      final dir = glyph == ControlGlyph.next ? 1.0 : -1.0;
      for (final dx in [-g * 0.42, g * 0.42]) {
        final p = Path()
          ..moveTo(s / 2 + dx - dir * g * 0.45, s / 2 - g * 0.6)
          ..lineTo(s / 2 + dx + dir * g * 0.45, s / 2)
          ..lineTo(s / 2 + dx - dir * g * 0.45, s / 2 + g * 0.6)
          ..close();
        cv.drawPath(
          p,
          Paint()
            ..color = colors.ink
            ..style = PaintingStyle.stroke
            ..strokeWidth = s * 0.045
            ..strokeJoin = StrokeJoin.round,
        );
      }
    }
  }

  /// "Bloco": quadrado de contorno grosso com sombra dura deslocada,
  /// como um cartaz impresso. Laterais só com o contorno.
  void _hifi(Canvas cv, double s) {
    final c = Offset(s / 2, s / 2);
    final stroke = s * 0.04;
    if (_main) {
      final side = s * 0.78;
      final off = s * 0.07;
      final rect = Rect.fromCenter(
        center: c - Offset(off / 2, off / 2),
        width: side,
        height: side,
      );
      final rr = RRect.fromRectAndRadius(rect, Radius.circular(s * 0.06));
      // Sombra dura (sem desfoque) na cor da tinta.
      cv.drawRRect(rr.shift(Offset(off, off)), Paint()..color = colors.ink);
      cv.drawRRect(rr, Paint()..color = colors.accent);
      cv.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..color = colors.ink,
      );
      _fillGlyph(cv, rect.center, s * 0.3, colors.onAccent);
    } else {
      final side = s * 0.64;
      final rr = RRect.fromRectAndRadius(
        Rect.fromCenter(center: c, width: side, height: side),
        Radius.circular(s * 0.05),
      );
      cv.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke * 0.8
          ..color = colors.ink,
      );
      _fillGlyph(cv, c, s * 0.26, colors.ink);
    }
  }

  /// Anel grosso aberto em cima, como o marcador de um mostrador.
  void _ring(Canvas cv, double s) {
    final c = Offset(s / 2, s / 2);
    final w = s * (_main ? 0.08 : 0.045);
    final r = s * (_main ? 0.44 : 0.36);
    cv.drawArc(
      Rect.fromCircle(center: c, radius: r),
      -math.pi / 2 + 0.35,
      2 * math.pi - 0.7,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..strokeCap = StrokeCap.round
        ..color = _main ? colors.accent : colors.ink.withValues(alpha: 0.4),
    );
    if (_main) {
      cv.drawCircle(
        Offset(c.dx, c.dy - r),
        w * 0.55,
        Paint()..color = colors.accent,
      );
    }
    _fillGlyph(
      cv,
      c,
      s * (_main ? 0.3 : 0.26),
      _main ? colors.accent : colors.ink,
    );
  }

  /// "Folha": cantos opostos muito arredondados e os outros dois quase
  /// retos — forma orgânica, inclinada na direção do movimento.
  void _pixel(Canvas cv, double s) {
    final c = Offset(s / 2, s / 2);
    final side = s * (_main ? 0.9 : 0.66);
    final rect = Rect.fromCenter(center: c, width: side, height: side);
    final big = Radius.circular(side * 0.5);
    final small = Radius.circular(side * 0.12);
    // "Anterior" espelha a folha: aponta para trás.
    final back = glyph == ControlGlyph.previous;
    final rr = RRect.fromRectAndCorners(
      rect,
      topLeft: back ? small : big,
      topRight: back ? big : small,
      bottomLeft: back ? big : small,
      bottomRight: back ? small : big,
    );
    if (_main) {
      cv.drawRRect(rr, Paint()..color = colors.accent);
      _fillGlyph(cv, c, s * 0.32, colors.onAccent);
    } else {
      cv.drawRRect(rr, Paint()..color = colors.ink.withValues(alpha: 0.1));
      _fillGlyph(cv, c, s * 0.26, colors.ink);
    }
  }

  /// "Mostrador": como o aro de um relógio — marcas finas à volta, as das
  /// horas na cor de destaque; o centro cheio no botão principal.
  void _sketch(Canvas cv, double s) {
    final c = Offset(s / 2, s / 2);
    final outer = s * (_main ? 0.49 : 0.42);
    final ticks = _main ? 48 : 24;
    final tick = Paint()..strokeCap = StrokeCap.round;
    for (var i = 0; i < ticks; i++) {
      final a = i / ticks * 2 * math.pi - math.pi / 2;
      final hour = i % (ticks ~/ 12) == 0;
      final len = s * (hour ? 0.07 : 0.035);
      tick
        ..strokeWidth = s * (hour ? 0.022 : 0.011)
        ..color = hour && _main
            ? colors.accent
            : colors.ink.withValues(alpha: hour ? 0.7 : 0.35);
      final dir = Offset(math.cos(a), math.sin(a));
      cv.drawLine(c + dir * (outer - len), c + dir * outer, tick);
    }
    if (_main) {
      cv.drawCircle(c, s * 0.34, Paint()..color = colors.accent);
      _fillGlyph(cv, c, s * 0.26, colors.onAccent);
    } else {
      _fillGlyph(cv, c, s * 0.26, colors.ink);
    }
  }

  /// "Ícones": sem fundo nenhum. Play/pausa grande e cheio; anterior e
  /// seguinte como duas setas encostadas (◀◀ ▶▶), como num leitor de letras.
  void _glyph(Canvas cv, double s) {
    final c = Offset(s / 2, s / 2);
    if (_main) {
      _fillGlyph(cv, c, s * 0.5, colors.ink);
      return;
    }
    final g = s * 0.36;
    final dir = glyph == ControlGlyph.next ? 1.0 : -1.0;
    final fill = Paint()
      ..color = colors.ink
      ..isAntiAlias = true;
    final round = Paint()
      ..color = colors.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = g * 0.1
      ..strokeJoin = StrokeJoin.round;
    // Duas setas que se tocam no centro, a apontar na direção do salto.
    for (final k in [-1.0, 1.0]) {
      final tipX = c.dx + dir * (k > 0 ? g * 0.5 : 0);
      final baseX = tipX - dir * g * 0.5;
      final p = Path()
        ..moveTo(baseX, c.dy - g * 0.42)
        ..lineTo(tipX, c.dy)
        ..lineTo(baseX, c.dy + g * 0.42)
        ..close();
      cv
        ..drawPath(p, fill)
        ..drawPath(p, round);
    }
  }

  @override
  bool shouldRepaint(ControlPainter old) =>
      old.style != style ||
      old.glyph != glyph ||
      old.colors != colors ||
      old.morph != morph;
}

/// Botão de controlo desenhado no estilo escolhido. A única animação é o
/// play ↔ pausa a transformar-se (300 ms, fast_out_slow_in); sem halo,
/// ressalto nem afundamento.
class StyledControlButton extends StatefulWidget {
  const StyledControlButton({
    super.key,
    required this.style,
    required this.glyph,
    required this.colors,
    required this.size,
    required this.onTap,
    this.semanticLabel,
  });

  final ControlStyle style;
  final ControlGlyph glyph;
  final ControlColors colors;
  final double size;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  State<StyledControlButton> createState() => _StyledControlButtonState();
}

class _StyledControlButtonState extends State<StyledControlButton>
    with TickerProviderStateMixin {
  // Anterior/seguinte: a seta desliza na direção do salto e volta.
  late final AnimationController _nudge = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
  );

  late final AnimationController _morph = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
    value: widget.glyph == ControlGlyph.pause ? 1 : 0,
  );

  @override
  void didUpdateWidget(StyledControlButton old) {
    super.didUpdateWidget(old);
    if (widget.glyph == old.glyph) return;
    if (widget.glyph == ControlGlyph.pause) {
      _morph.forward();
    } else if (widget.glyph == ControlGlyph.play) {
      _morph.reverse();
    }
  }

  @override
  void dispose() {
    _morph.dispose();
    _nudge.dispose();
    super.dispose();
  }

  bool get _isMain =>
      widget.glyph == ControlGlyph.play || widget.glyph == ControlGlyph.pause;

  void _tap() {
    if (!_isMain) _nudge.forward(from: 0);
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final dir = widget.glyph == ControlGlyph.previous ? -1.0 : 1.0;
    return Semantics(
      button: true,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap == null ? null : _tap,
        child: AnimatedBuilder(
          animation: Listenable.merge([_morph, _nudge]),
          builder: (context, _) {
            final n = Curves.fastOutSlowIn.transform(_nudge.value);
            return Transform.translate(
              offset: Offset(
                dir * widget.size * 0.16 * math.sin(math.pi * n),
                0,
              ),
              child: CustomPaint(
                size: Size.square(widget.size),
                painter: ControlPainter(
                  style: widget.style,
                  glyph: widget.glyph,
                  colors: widget.colors,
                  morph: _isMain
                      ? Curves.fastOutSlowIn.transform(_morph.value)
                      : null,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Como gira o ícone quando o [SpinIcon.trigger] muda.
enum IconSpin {
  /// Volta completa no plano (repetir).
  turn,

  /// Volta completa em torno do eixo horizontal (aleatório).
  flip,
}

/// Ícone que faz uma volta (300 ms, fast_out_slow_in) sempre que [trigger]
/// muda — ligar/desligar o aleatório, mudar o modo de repetição. A cor
/// também transita, sem mais nenhum efeito.
class SpinIcon extends StatefulWidget {
  const SpinIcon({
    super.key,
    required this.icon,
    required this.size,
    required this.color,
    required this.trigger,
    this.spin = IconSpin.turn,
  });

  final IconData icon;
  final double size;
  final Color color;
  final Object? trigger;
  final IconSpin spin;

  @override
  State<SpinIcon> createState() => _SpinIconState();
}

class _SpinIconState extends State<SpinIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
  );

  @override
  void didUpdateWidget(SpinIcon old) {
    super.didUpdateWidget(old);
    if (widget.trigger != old.trigger) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: widget.color),
      duration: const Duration(milliseconds: 300),
      builder: (context, color, _) => AnimatedBuilder(
        animation: _c,
        builder: (context, child) {
          final a = 2 * math.pi * Curves.fastOutSlowIn.transform(_c.value);
          final m = widget.spin == IconSpin.turn
              ? Matrix4.rotationZ(a)
              : (Matrix4.identity()
                  ..setEntry(3, 2, 0.002)
                  ..rotateX(a));
          return Transform(
            alignment: Alignment.center,
            transform: m,
            child: child,
          );
        },
        child: Icon(widget.icon, size: widget.size, color: color),
      ),
    );
  }
}

/// Play ↔ pausa a transformar-se (300 ms, fast_out_slow_in), para os botões
/// que não usam o [StyledControlButton] (cartão da página inicial, letras,
/// mini janela do Windows…). Só desenha o glifo: o fundo é de quem o usa.
class PlayPauseGlyph extends StatefulWidget {
  const PlayPauseGlyph({
    super.key,
    required this.playing,
    required this.size,
    required this.color,
  });

  final bool playing;

  /// Lado da caixa do ícone (como o `size` de um [Icon]).
  final double size;
  final Color color;

  @override
  State<PlayPauseGlyph> createState() => _PlayPauseGlyphState();
}

class _PlayPauseGlyphState extends State<PlayPauseGlyph>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
    value: widget.playing ? 1 : 0,
  );

  @override
  void didUpdateWidget(PlayPauseGlyph old) {
    super.didUpdateWidget(old);
    if (widget.playing == old.playing) return;
    widget.playing ? _c.forward() : _c.reverse();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) => CustomPaint(
        size: Size.square(widget.size),
        painter: _GlyphMorphPainter(
          Curves.fastOutSlowIn.transform(_c.value),
          widget.color,
        ),
      ),
    );
  }
}

class _GlyphMorphPainter extends CustomPainter {
  const _GlyphMorphPainter(this.t, this.color);
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final g = size.shortestSide * 0.62;
    final path = ControlPainter.morphPath(size.center(Offset.zero), g, t);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..isAntiAlias = true,
    );
    // Traço da mesma cor arredonda as pontas.
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = g * 0.08
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_GlyphMorphPainter old) =>
      old.t != t || old.color != color;
}

/// Anterior/seguinte: o filho desliza um pouco na direção do salto e volta
/// (300 ms). Ouve o toque sem o consumir, por isso convive com qualquer
/// botão por dentro. [dir]: -1 anterior, 1 seguinte.
class TapNudge extends StatefulWidget {
  const TapNudge({super.key, required this.dir, required this.child});

  final double dir;
  final Widget child;

  @override
  State<TapNudge> createState() => _TapNudgeState();
}

class _TapNudgeState extends State<TapNudge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
  );

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerUp: (_) => _c.forward(from: 0),
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, child) {
          final n = Curves.fastOutSlowIn.transform(_c.value);
          return Transform.translate(
            offset: Offset(widget.dir * 5 * math.sin(math.pi * n), 0),
            child: child,
          );
        },
        child: widget.child,
      ),
    );
  }
}
