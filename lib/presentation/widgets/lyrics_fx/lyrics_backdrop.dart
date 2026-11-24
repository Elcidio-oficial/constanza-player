import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';

/// Cena animada atrás da letra. Cada uma é desenhada à mão (CustomPainter),
/// com as cores da capa e — quando há análise de áudio — a energia real da
/// música a mexer na cena.
enum LyricsBackdrop {
  none,
  bubbles,
  beams,
  lava,
  silk,
  vinyl,
  skyline,
  constellation,
  ripples,
  horizon,
  paper,
  prism,
}

/// Cores da cena (vindas da capa) já ajustadas ao tema.
@immutable
class BackdropColors {
  const BackdropColors(this.a, this.b, this.c, {required this.dark});
  final Color a, b, c;
  final bool dark;

  @override
  bool operator ==(Object other) =>
      other is BackdropColors &&
      other.a == a &&
      other.b == b &&
      other.c == c &&
      other.dark == dark;

  @override
  int get hashCode => Object.hash(a, b, c, dark);
}

/// Widget de fundo: corre o seu próprio relógio (a cena respira mesmo em
/// pausa) e lê a energia da música pela [energyOf] (0–1, opcional).
class LyricsBackdropView extends StatefulWidget {
  const LyricsBackdropView({
    super.key,
    required this.kind,
    required this.colors,
    this.position,
    this.energyOf,
    this.intensity = 1,
    this.animate = true,
    this.fadeEdges = false,
  });

  final LyricsBackdrop kind;
  final BackdropColors colors;

  /// Posição da música (para a energia); sem ela a cena só respira.
  final ValueListenable<Duration>? position;
  final double Function(Duration)? energyOf;

  /// 0–1 — mais baixo nas pré-visualizações pequenas.
  final double intensity;

  /// false = um único frame fixo (miniaturas; não gasta CPU).
  final bool animate;

  /// Desvanece o topo e a base — para cenas numa área parcial (Modo Carro),
  /// onde um corte a direito por cima dos controlos fica feio.
  final bool fadeEdges;

  @override
  State<LyricsBackdropView> createState() => _LyricsBackdropViewState();
}

class _LyricsBackdropViewState extends State<LyricsBackdropView>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _frame = _Frame();

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
    _frame.update(6, 0.45); // pose inicial bonita, também a do modo estático
    if (widget.animate && widget.kind != LyricsBackdrop.none) _ticker.start();
  }

  @override
  void didUpdateWidget(LyricsBackdropView old) {
    super.didUpdateWidget(old);
    final run = widget.animate && widget.kind != LyricsBackdrop.none;
    if (!run && _ticker.isActive) _ticker.stop();
    if (run && !_ticker.isActive) _ticker.start();
  }

  void _tick(Duration elapsed) {
    final t = elapsed.inMicroseconds / 1e6;
    final pos = widget.position?.value;
    final raw = pos == null ? null : widget.energyOf?.call(pos);
    // Sem análise: pulso lento e suave (a cena nunca fica morta).
    final target = raw ?? (0.25 + 0.2 * math.sin(t * 2 * math.pi / 3.2));
    // VU: ataque rápido, queda lenta.
    final e = _frame.energy;
    final next = e + (target - e) * (target > e ? 0.35 : 0.06);
    // Picos: subida brusca acima da média lenta → "batida" (para Ondas).
    _frame.avg += (next - _frame.avg) * 0.02;
    final beat = next - _frame.avg > 0.12 && t - _frame.lastBeat > 0.28;
    if (beat) _frame.beats.add(t);
    if (beat) _frame.lastBeat = t;
    _frame.beats.removeWhere((b) => t - b > 4);
    _frame.update(t, next);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.kind == LyricsBackdrop.none) return const SizedBox.expand();
    final scene = RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _BackdropPainter(
          kind: widget.kind,
          colors: widget.colors,
          frame: _frame,
          intensity: widget.intensity,
        ),
      ),
    );
    if (!widget.fadeEdges) return scene;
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
        stops: [0, 0.14, 0.8, 1],
      ).createShader(r),
      child: scene,
    );
  }
}

/// Estado por frame partilhado com o painter (repaint por notifier, sem
/// reconstruir widgets).
class _Frame extends ChangeNotifier {
  double t = 0;
  double energy = 0.3;
  double avg = 0.3;
  double lastBeat = -10;
  final beats = <double>[];

  void update(double time, double e) {
    t = time;
    energy = e;
    notifyListeners();
  }
}

class _BackdropPainter extends CustomPainter {
  _BackdropPainter({
    required this.kind,
    required this.colors,
    required this.frame,
    required this.intensity,
  }) : super(repaint: frame);

  final LyricsBackdrop kind;
  final BackdropColors colors;
  final _Frame frame;
  final double intensity;

  /// Opacidade base: mais contida no claro (o texto escuro precisa de ar).
  double get _o => (colors.dark ? 1.0 : 0.7) * intensity;

  Color _c(Color c, double a) => c.withValues(alpha: (a * _o).clamp(0.0, 1.0));

  @override
  void paint(Canvas canvas, Size s) {
    if (s.isEmpty) return;
    canvas.clipRect(Offset.zero & s);
    switch (kind) {
      case LyricsBackdrop.none:
        return;
      case LyricsBackdrop.bubbles:
        _bubbles(canvas, s);
      case LyricsBackdrop.beams:
        _beams(canvas, s);
      case LyricsBackdrop.lava:
        _lava(canvas, s);
      case LyricsBackdrop.silk:
        _silk(canvas, s);
      case LyricsBackdrop.vinyl:
        _vinyl(canvas, s);
      case LyricsBackdrop.skyline:
        _skyline(canvas, s);
      case LyricsBackdrop.constellation:
        _constellation(canvas, s);
      case LyricsBackdrop.ripples:
        _ripples(canvas, s);
      case LyricsBackdrop.horizon:
        _horizon(canvas, s);
      case LyricsBackdrop.paper:
        _paper(canvas, s);
      case LyricsBackdrop.prism:
        _prism(canvas, s);
    }
  }

  double get t => frame.t;
  double get e => frame.energy;

  // ── 1. Bolhas: círculos e bolinhas a subir, com brilho e aro ────
  void _bubbles(Canvas canvas, Size s) {
    final rnd = math.Random(3);
    final cols = [colors.a, colors.b, colors.c];
    final ink = colors.dark ? Colors.white : colors.a;
    for (var i = 0; i < 34; i++) {
      final big = i % 7 == 0;
      final r =
          s.shortestSide *
          (big
              ? 0.09 + rnd.nextDouble() * 0.07
              : 0.012 + rnd.nextDouble() * 0.03);
      final sp = (big ? 0.025 : 0.05) + rnd.nextDouble() * 0.05;
      final y = (1.15 - ((rnd.nextDouble() + t * sp) % 1.3)) * s.height;
      final x =
          rnd.nextDouble() * s.width +
          s.width * 0.03 * math.sin(t * (0.5 + rnd.nextDouble()) + i);
      final c = Offset(x, y);
      // Bolhas grandes "respiram" com a música.
      final rr = r * (1 + (big ? 0.12 : 0.05) * e);
      final col = cols[i % 3];
      canvas.drawCircle(
        c,
        rr,
        Paint()
          ..shader = ui.Gradient.radial(
            c.translate(-rr * 0.35, -rr * 0.35),
            rr * 1.3,
            [_c(col, big ? 0.32 : 0.45), _c(col, 0.06)],
          ),
      );
      canvas.drawCircle(
        c,
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = big ? 1.6 : 1
          ..color = _c(ink, big ? 0.22 : 0.16),
      );
      // Reflexo — é o que faz parecer uma bolha e não um ponto.
      canvas.drawCircle(
        c.translate(-rr * 0.38, -rr * 0.38),
        rr * 0.18,
        Paint()..color = _c(Colors.white, colors.dark ? 0.35 : 0.6),
      );
    }
  }

  // ── 2. Feixes: barras diagonais que nascem em baixo e sobem ────
  void _beams(Canvas canvas, Size s) {
    final cols = [colors.a, colors.b, colors.c];
    const n = 9;
    const angle = -0.62; // ~35° — inclinadas para a direita, a subir
    final len = s.longestSide * 1.6;
    canvas.save();
    canvas.translate(s.width * 0.5, s.height);
    canvas.rotate(angle);
    for (var i = 0; i < n; i++) {
      final spacing = s.longestSide / n * 1.4;
      final x = -s.longestSide * 0.7 + i * spacing;
      final w = spacing * (0.32 + 0.14 * math.sin(i * 1.7)) * (1 + 0.25 * e);
      // Cada feixe sobe num ciclo próprio, desfasado dos vizinhos.
      final speed = 0.08 + (i % 3) * 0.025;
      final head = ((t * speed + i * 0.17) % 1.4) * len;
      final col = cols[i % 3];
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, -head, w, head * 0.9 + 40),
        Radius.circular(w / 2),
      );
      canvas.drawRRect(
        rect,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, -head),
            Offset(0, 0),
            [_c(col, 0), _c(col, 0.42 + 0.2 * e), _c(col, 0.08)],
            const [0, 0.18, 1],
          )
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
      );
    }
    canvas.restore();
  }

  // ── 2. Lava: bolhas de cor lentas que se fundem ─────────────────
  void _lava(Canvas canvas, Size s) {
    final cols = [colors.a, colors.b, colors.c, colors.a];
    for (var k = 0; k < 4; k++) {
      final ph = k * 1.7;
      final cx = s.width * (0.5 + 0.38 * math.sin(t * 0.11 + ph));
      final cy = s.height * (0.5 + 0.4 * math.cos(t * 0.08 + ph * 1.3));
      final r =
          s.shortestSide *
          (0.42 + 0.08 * math.sin(t * 0.3 + ph)) *
          (1 + 0.12 * e);
      canvas.drawCircle(
        Offset(cx, cy),
        r,
        Paint()
          ..shader = ui.Gradient.radial(Offset(cx, cy), r, [
            _c(cols[k], 0.42),
            _c(cols[k], 0),
          ]),
      );
    }
  }

  // ── 3. Seda: fitas largas que se dobram ─────────────────────────
  void _silk(Canvas canvas, Size s) {
    final cols = [colors.a, colors.b, colors.c];
    for (var k = 0; k < 5; k++) {
      final c = cols[k % 3];
      final y0 = s.height * (0.15 + k * 0.17);
      final path = Path()..moveTo(-40, y0);
      final p1 = Offset(
        s.width * 0.3,
        y0 + s.height * 0.18 * math.sin(t * 0.25 + k),
      );
      final p2 = Offset(
        s.width * 0.7,
        y0 - s.height * 0.18 * math.cos(t * 0.2 + k * 0.7),
      );
      path.cubicTo(
        p1.dx,
        p1.dy,
        p2.dx,
        p2.dy,
        s.width + 40,
        y0 + 30 * math.sin(t * 0.3 + k),
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = s.height * (0.07 + 0.04 * e)
          ..strokeCap = StrokeCap.round
          ..shader = ui.Gradient.linear(
            Offset(0, y0),
            Offset(s.width, y0),
            [_c(c, 0), _c(c, 0.5), _c(c, 0.1)],
            const [0, 0.5, 1],
          )
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
      );
    }
  }

  // ── 4. Vinil: disco gigante a girar a partir do canto ───────────
  void _vinyl(Canvas canvas, Size s) {
    final r = s.longestSide * 0.62;
    final c = Offset(s.width * 1.02, s.height * 0.72);
    final ink = colors.dark ? Colors.white : Colors.black;
    canvas.drawCircle(c, r, Paint()..color = _c(colors.a, 0.16));
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var rr = r * 0.3; rr < r; rr += 7) {
      groove.color = _c(ink, 0.05 + 0.04 * ((rr / 7).floor() % 3 == 0 ? 1 : 0));
      canvas.drawCircle(c, rr, groove);
    }
    // Reflexo que gira com a música (33⅓ rpm ≈ 0,55 rot/s).
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = SweepGradient(
          transform: GradientRotation(t * 3.49),
          colors: [
            _c(ink, 0),
            _c(ink, 0.10 + 0.08 * e),
            _c(ink, 0),
            _c(ink, 0),
            _c(ink, 0.08 + 0.06 * e),
            _c(ink, 0),
          ],
          stops: const [0, 0.06, 0.14, 0.5, 0.56, 0.64],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    canvas.drawCircle(c, r * 0.28, Paint()..color = _c(colors.b, 0.45));
  }

  // ── 5. Skyline: barras de equalizador desfocadas no fundo ───────
  void _skyline(Canvas canvas, Size s) {
    const n = 28;
    final w = s.width / n;
    for (var i = 0; i < n; i++) {
      final ph = i * 0.55;
      final h =
          s.height *
          (0.12 +
              0.42 *
                  (0.5 + 0.5 * math.sin(t * (1.1 + (i % 5) * 0.23) + ph)) *
                  (0.4 + e));
      final color = Color.lerp(colors.a, colors.b, i / n)!;
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(i * w + w * 0.15, s.height - h, w * 0.7, h + 20),
        Radius.circular(w * 0.35),
      );
      canvas.drawRRect(
        rect,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(0, s.height - h),
            Offset(0, s.height),
            [_c(color, 0.6), _c(color, 0.04)],
          )
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }
  }

  // ── 6. Constelação: estrelas à deriva ligadas por fios ──────────
  void _constellation(Canvas canvas, Size s) {
    final rnd = math.Random(7);
    final pts = <Offset>[];
    for (var i = 0; i < 38; i++) {
      final bx = rnd.nextDouble(), by = rnd.nextDouble();
      final sp = 0.02 + rnd.nextDouble() * 0.03;
      pts.add(
        Offset(
          ((bx + math.sin(t * sp + i) * 0.05) % 1) * s.width,
          ((by + t * sp * 0.15) % 1) * s.height,
        ),
      );
    }
    final ink = colors.dark ? Colors.white : colors.a;
    final link = Paint()..strokeWidth = 1;
    final maxD = s.shortestSide * 0.22;
    for (var i = 0; i < pts.length; i++) {
      for (var j = i + 1; j < pts.length; j++) {
        final d = (pts[i] - pts[j]).distance;
        if (d < maxD) {
          link.color = _c(colors.b, (1 - d / maxD) * (0.22 + 0.25 * e));
          canvas.drawLine(pts[i], pts[j], link);
        }
      }
    }
    for (var i = 0; i < pts.length; i++) {
      final tw = 0.5 + 0.5 * math.sin(t * 2 + i * 1.3);
      canvas.drawCircle(
        pts[i],
        1.6 + 1.6 * tw,
        Paint()..color = _c(ink, 0.35 + 0.4 * tw),
      );
    }
  }

  // ── 7. Ondas: anéis que nascem em cada batida ───────────────────
  void _ripples(Canvas canvas, Size s) {
    final c = Offset(s.width * 0.5, s.height * 0.45);
    final maxR = s.longestSide * 0.8;
    // Anel de fundo permanente, para nunca ficar vazio.
    final beats = [
      ...frame.beats,
      for (var k = 0; k < 3; k++) (t / 1.6).floor() * 1.6 - k * 1.6,
    ];
    for (final b in beats) {
      final age = t - b;
      if (age < 0 || age > 4) continue;
      final p = age / 4;
      final r = maxR * Curves.easeOutCubic.transform(p);
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2 + 10 * (1 - p)
          ..color = _c(Color.lerp(colors.a, colors.b, p)!, 0.6 * (1 - p))
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }
    canvas.drawCircle(
      c,
      s.shortestSide * (0.18 + 0.05 * e),
      Paint()
        ..shader = ui.Gradient.radial(c, s.shortestSide * 0.3, [
          _c(colors.c, 0.45),
          _c(colors.c, 0),
        ]),
    );
  }

  // ── 8. Horizonte: grelha em perspetiva a correr, sol ao fundo ───
  void _horizon(Canvas canvas, Size s) {
    final hz = s.height * 0.62;
    final sun = Offset(s.width / 2, hz);
    final sr = s.width * (0.28 + 0.03 * e);
    // Camada própria: o dstOut só recorta o sol, não o ecrã inteiro.
    canvas.saveLayer(Rect.fromLTWH(0, 0, s.width, hz), Paint());
    canvas.drawCircle(
      sun,
      sr,
      Paint()
        ..shader = ui.Gradient.linear(sun.translate(0, -sr), sun, [
          _c(colors.b, 0.5),
          _c(colors.a, 0.35),
        ]),
    );
    // Faixas recortadas no sol, a subir.
    final cut = Paint()..blendMode = BlendMode.dstOut;
    for (var k = 0; k < 6; k++) {
      final y = hz - ((t * 12 + k * sr / 6) % sr);
      canvas.drawRect(
        Rect.fromLTWH(0, y, s.width, 2 + k * 0.8),
        cut..color = Colors.black,
      );
    }
    canvas.restore();
    final line = Paint()
      ..strokeWidth = 1.2
      ..color = _c(colors.a, 0.35);
    for (var k = -12; k <= 12; k++) {
      canvas.drawLine(
        Offset(s.width / 2 + k * 18, hz),
        Offset(s.width / 2 + k * s.width * 0.22, s.height),
        line,
      );
    }
    for (var k = 0; k < 10; k++) {
      final p = ((k + (t * 0.5) % 1) / 10);
      final y = hz + (s.height - hz) * p * p;
      line.color = _c(colors.a, 0.08 + 0.35 * p);
      canvas.drawLine(Offset(0, y), Offset(s.width, y), line);
    }
  }

  // ── 9. Papel: recortes geométricos a cair e a girar ─────────────
  void _paper(Canvas canvas, Size s) {
    final rnd = math.Random(11);
    final cols = [colors.a, colors.b, colors.c];
    for (var i = 0; i < 26; i++) {
      final x0 = rnd.nextDouble();
      final sp = 0.03 + rnd.nextDouble() * 0.04;
      final size = 10 + rnd.nextDouble() * 22;
      final shape = i % 3;
      final y = ((rnd.nextDouble() + t * sp) % 1.15 - 0.1) * s.height;
      final x = x0 * s.width + 24 * math.sin(t * 0.6 + i);
      final rot = t * (0.4 + rnd.nextDouble()) + i;
      // Achatamento simula o papel a virar no ar.
      final flip = math.cos(t * (0.8 + rnd.nextDouble()) + i).abs() * 0.8 + 0.2;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(rot);
      canvas.scale(1, flip);
      final p = Paint()..color = _c(cols[i % 3], 0.28 + 0.15 * e);
      switch (shape) {
        case 0:
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(
                center: Offset.zero,
                width: size,
                height: size * 0.6,
              ),
              const Radius.circular(2),
            ),
            p,
          );
        case 1:
          canvas.drawPath(
            Path()
              ..moveTo(0, -size / 2)
              ..lineTo(size / 2, size / 2)
              ..lineTo(-size / 2, size / 2)
              ..close(),
            p,
          );
        default:
          canvas.drawArc(
            Rect.fromCircle(center: Offset.zero, radius: size / 2),
            0,
            math.pi,
            false,
            p
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3,
          );
      }
      canvas.restore();
    }
  }

  // ── 10. Prisma: sólidos de vidro a flutuar e a rodar ────────────
  void _prism(Canvas canvas, Size s) {
    final cols = [colors.a, colors.b, colors.c];
    for (var k = 0; k < 5; k++) {
      final sides = 3 + k % 4;
      final r = s.shortestSide * (0.16 + 0.05 * (k % 3)) * (1 + 0.1 * e);
      final c = Offset(
        s.width * (0.15 + 0.7 * (0.5 + 0.5 * math.sin(t * 0.07 + k * 1.9))),
        s.height * (0.1 + 0.8 * (0.5 + 0.5 * math.cos(t * 0.05 + k * 2.3))),
      );
      final rot = t * (k.isEven ? 0.12 : -0.09) + k;
      final path = Path();
      for (var i = 0; i <= sides; i++) {
        final a = rot + i * 2 * math.pi / sides;
        final p = c + Offset(math.cos(a), math.sin(a)) * r;
        i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      final col = cols[k % 3];
      // Corpo de vidro: gradiente + aresta luminosa.
      canvas.drawPath(
        path,
        Paint()
          ..shader = ui.Gradient.linear(c - Offset(r, r), c + Offset(r, r), [
            _c(col, 0.26),
            _c(col, 0.04),
          ]),
      );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = _c(colors.dark ? Colors.white : col, 0.18 + 0.2 * e),
      );
    }
  }

  @override
  bool shouldRepaint(_BackdropPainter old) =>
      old.kind != kind || old.colors != colors || old.intensity != intensity;
}
