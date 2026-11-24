import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:intl/intl.dart';
import 'package:on_audio_query/on_audio_query.dart' show ArtworkType;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:constanza_player/domain/entities/song.dart';
import 'package:constanza_player/l10n/gen/app_localizations.dart';
import 'package:constanza_player/presentation/providers/artwork_provider.dart';
import 'package:constanza_player/presentation/widgets/artwork_image.dart';
import 'package:constanza_player/presentation/widgets/controls/control_style.dart';

// ============================================================
// ESTILOS DO ECRÃ DE REPOUSO
// ============================================================

enum IdleStyle {
  /// Hora grande à esquerda, capa e texto alinhados como numa revista.
  editorial,

  /// Gira-discos: a capa é o selo de um disco que roda enquanto toca.
  turntable,

  /// Cartaz suíço: capa sangrada em cima, grelha e filetes por baixo.
  swiss,

  /// Só a hora, enorme, em duas linhas; a música é uma nota de rodapé.
  clock,

  /// A própria capa, desfocada, a encher o ecrã.
  aura,

  /// Galeria: a capa emoldurada numa parede, com a legenda de museu.
  gallery,

  /// Anel: a capa redonda e o progresso a desenhar um anel à volta.
  ring,

  /// Duas metades: bloco de cor com a hora, capa a preencher a outra.
  split,

  /// Duotone: a capa a duas cores (sombra e destaque), de ponta a ponta.
  duotone,

  /// Alinhamento: a música atual e as seguintes, como um programa.
  lineup,
}

String idleStyleName(AppLocalizations l10n, IdleStyle s) => switch (s) {
  IdleStyle.editorial => l10n.idleStyleEditorial,
  IdleStyle.turntable => l10n.idleStyleTurntable,
  IdleStyle.swiss => l10n.idleStyleSwiss,
  IdleStyle.clock => l10n.idleStyleClock,
  IdleStyle.aura => l10n.idleStyleAura,
  IdleStyle.gallery => l10n.idleStyleGallery,
  IdleStyle.ring => l10n.idleStyleRing,
  IdleStyle.split => l10n.idleStyleSplit,
  IdleStyle.duotone => l10n.idleStyleDuotone,
  IdleStyle.lineup => l10n.idleStyleLineup,
};

class IdleStyleNotifier extends StateNotifier<IdleStyle> {
  IdleStyleNotifier() : super(IdleStyle.editorial) {
    _load();
  }

  static const _key = 'idle_screen_style';

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final i = p.getInt(_key) ?? 0;
    if (mounted) {
      state = IdleStyle.values[i.clamp(0, IdleStyle.values.length - 1)];
    }
  }

  Future<void> set(IdleStyle s) async {
    state = s;
    final p = await SharedPreferences.getInstance();
    await p.setInt(_key, s.index);
  }
}

final idleStyleProvider = StateNotifierProvider<IdleStyleNotifier, IdleStyle>(
  (ref) => IdleStyleNotifier(),
);

/// Tudo o que um estilo precisa para se desenhar.
@immutable
class IdleData {
  const IdleData({
    required this.song,
    required this.isPlaying,
    required this.progress,
    required this.position,
    required this.duration,
    required this.next,
    required this.now,
    required this.locale,
    required this.vibrant,
    required this.accent,
    required this.ground,
    required this.controlStyle,
    required this.l10n,
    required this.onToggle,
    required this.onPrev,
    required this.onNext,
  });

  final Song? song;
  final bool isPlaying;
  final double progress;
  final String position;
  final String duration;
  final List<Song> next;
  final DateTime now;
  final String locale;

  /// Cor viva da capa, sem ajustes.
  final Color vibrant;

  /// Destaque claro, para texto/linhas sobre fundo escuro.
  final Color accent;

  /// Fundo escuro tingido pela capa.
  final Color ground;

  final ControlStyle controlStyle;
  final AppLocalizations l10n;
  final VoidCallback onToggle;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  String get hh => now.hour.toString().padLeft(2, '0');
  String get mm => now.minute.toString().padLeft(2, '0');
  String get time => DateFormat.Hm(locale).format(now);
  String get date => DateFormat('EEEE, d MMMM', locale).format(now);
  String get title => song?.title ?? '';
  String get artist => song?.artist ?? '';
  int get songId => song?.numericId ?? 0;
}

/// Desenha o estilo escolhido.
class IdleStyleView extends StatelessWidget {
  const IdleStyleView({super.key, required this.style, required this.data});

  final IdleStyle style;
  final IdleData data;

  @override
  Widget build(BuildContext context) {
    return switch (style) {
      IdleStyle.editorial => _Editorial(d: data),
      IdleStyle.turntable => _Turntable(d: data),
      IdleStyle.swiss => _Swiss(d: data),
      IdleStyle.clock => _Clock(d: data),
      IdleStyle.aura => _Aura(d: data),
      IdleStyle.gallery => _Gallery(d: data),
      IdleStyle.ring => _Ring(d: data),
      IdleStyle.split => _Split(d: data),
      IdleStyle.duotone => _Duotone(d: data),
      IdleStyle.lineup => _Lineup(d: data),
    };
  }
}

// ============================================================
// PEÇAS COMUNS
// ============================================================

const _white = Colors.white;
const _muted = Color(0x99FFFFFF);
const _faint = Color(0x4DFFFFFF);

/// Algarismos de largura fixa: a hora não "dança" quando muda.
const _tabular = [FontFeature.tabularFigures()];

/// Botões de controlo no estilo escolhido, com cores dadas pelo estilo.
class _Controls extends StatelessWidget {
  const _Controls({
    required this.d,
    this.ink = _white,
    Color? accent,
    this.main = 72,
    this.side = 54,
    this.gap = 18,
    this.playFirst = false,
  }) : accent = accent ?? ink;

  final IdleData d;
  final Color ink;
  final Color accent;
  final double main;
  final double side;
  final double gap;

  /// Play à esquerda e saltos à direita (estilos alinhados à esquerda).
  final bool playFirst;

  Widget _btn(ControlGlyph g, double size, VoidCallback? onTap, String label) {
    final cc = ControlColors.of(accent, ink);
    final Widget b;
    if (d.controlStyle == ControlStyle.classic) {
      final isMain = g == ControlGlyph.play || g == ControlGlyph.pause;
      b = Semantics(
        button: true,
        label: label,
        child: InkResponse(
          onTap: onTap,
          radius: size * 0.6,
          child: Container(
            width: size,
            height: size,
            decoration: isMain
                ? BoxDecoration(color: cc.accent, shape: BoxShape.circle)
                : null,
            child: Icon(
              switch (g) {
                ControlGlyph.play => Icons.play_arrow_rounded,
                ControlGlyph.pause => Icons.pause_rounded,
                ControlGlyph.previous => Icons.skip_previous_rounded,
                ControlGlyph.next => Icons.skip_next_rounded,
              },
              size: size * (isMain ? 0.55 : 0.62),
              color: isMain ? cc.onAccent : ink,
            ),
          ),
        ),
      );
    } else {
      b = StyledControlButton(
        style: d.controlStyle,
        glyph: g,
        colors: cc,
        size: size,
        onTap: onTap,
        semanticLabel: label,
      );
    }
    return Opacity(opacity: onTap == null ? 0.3 : 1, child: b);
  }

  @override
  Widget build(BuildContext context) {
    final play = _btn(
      d.isPlaying ? ControlGlyph.pause : ControlGlyph.play,
      main,
      d.onToggle,
      d.l10n.controlPlayPause,
    );
    final prev = _btn(
      ControlGlyph.previous,
      side,
      d.onPrev,
      d.l10n.controlPrevious,
    );
    final next = _btn(ControlGlyph.next, side, d.onNext, d.l10n.controlNext);
    if (playFirst) {
      return Row(
        children: [
          play,
          const Spacer(),
          prev,
          SizedBox(width: gap),
          next,
        ],
      );
    }
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        prev,
        SizedBox(width: gap),
        play,
        SizedBox(width: gap),
        next,
      ],
    );
  }
}

/// Linha fina de progresso com os tempos por baixo, alinhada à largura
/// que receber (sem margens próprias).
class _Hairline extends StatelessWidget {
  const _Hairline({
    required this.d,
    this.color,
    this.track = const Color(0x22FFFFFF),
    this.label = _faint,
    this.height = 2,
  });

  final IdleData d;
  final Color? color;
  final Color track;
  final Color label;
  final double height;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(color: label, fontSize: 11, fontFeatures: _tabular);
    return Column(
      children: [
        LayoutBuilder(
          builder: (_, box) => Stack(
            children: [
              Container(height: height, width: box.maxWidth, color: track),
              Container(
                height: height,
                width: box.maxWidth * d.progress.clamp(0.0, 1.0),
                color: color ?? d.accent,
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(d.position, style: style),
            Text(d.duration, style: style),
          ],
        ),
      ],
    );
  }
}

/// Capa a preencher a área (cover), em alta resolução.
class _ArtFill extends ConsumerWidget {
  const _ArtFill({required this.songId, this.colorFilter});

  final int songId;
  final ColorFilter? colorFilter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(artworkProvider.notifier);
    ref.watch(
      artworkProvider.select(
        (_) => identityHashCode(
          notifier.getArtwork(songId, ArtworkType.AUDIO, size: 900),
        ),
      ),
    );
    final data = notifier.getArtwork(songId, ArtworkType.AUDIO, size: 900);
    if (data == null || data.isEmpty) return const SizedBox.expand();
    Widget img = Image.memory(
      data,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      filterQuality: FilterQuality.high,
      width: double.infinity,
      height: double.infinity,
    );
    if (colorFilter != null) {
      img = ColorFiltered(colorFilter: colorFilter!, child: img);
    }
    return img;
  }
}

/// Capa quadrada com cantos dados (ou redonda).
Widget _art(IdleData d, double size, {double radius = 6, bool circle = false}) {
  if (d.song == null) return SizedBox(width: size, height: size);
  return AnimatedSwitcher(
    duration: const Duration(milliseconds: 450),
    child: ArtworkImage.song(
      key: ValueKey(d.song!.id),
      songId: d.songId,
      size: size,
      isCircle: circle,
      borderRadius: BorderRadius.circular(radius),
    ),
  );
}

/// Espaço reservado em baixo para a pista "Desliza para baixo".
const double _hintSpace = 52;

// ============================================================
// 1. EDITORIAL
// ============================================================

class _Editorial extends StatelessWidget {
  const _Editorial({required this.d});
  final IdleData d;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final art = ((w - 56) * 0.62).clamp(150.0, 300.0);
    return ColoredBox(
      color: d.ground,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 32, 28, _hintSpace),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                d.time,
                style: const TextStyle(
                  color: _white,
                  fontSize: 88,
                  height: 0.95,
                  fontWeight: FontWeight.w200,
                  letterSpacing: -3,
                  fontFeatures: _tabular,
                ),
              ),
              const SizedBox(height: 8),
              Text(d.date, style: const TextStyle(color: _muted, fontSize: 15)),
              const Spacer(),
              _art(d, art),
              const SizedBox(height: 22),
              Text(
                d.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _white,
                  fontSize: 26,
                  height: 1.15,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                d.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: d.accent, fontSize: 16),
              ),
              const SizedBox(height: 24),
              _Hairline(d: d),
              const SizedBox(height: 18),
              _Controls(d: d, accent: d.accent, playFirst: true),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================
// 2. GIRA-DISCOS
// ============================================================

class _Turntable extends StatefulWidget {
  const _Turntable({required this.d});
  final IdleData d;

  @override
  State<_Turntable> createState() => _TurntableState();
}

class _TurntableState extends State<_Turntable>
    with SingleTickerProviderStateMixin {
  // 33⅓ rpm ≈ 1,8 s por volta.
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  @override
  void initState() {
    super.initState();
    if (widget.d.isPlaying) _spin.repeat();
  }

  @override
  void didUpdateWidget(_Turntable old) {
    super.didUpdateWidget(old);
    if (widget.d.isPlaying && !_spin.isAnimating) _spin.repeat();
    if (!widget.d.isPlaying && _spin.isAnimating) _spin.stop();
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final w = MediaQuery.sizeOf(context).width;
    final disc = (w * 0.86).clamp(240.0, 420.0);
    return ColoredBox(
      color: const Color(0xFF0A0A0A),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, _hintSpace),
          child: Column(
            children: [
              Text(
                d.time,
                style: const TextStyle(
                  color: _muted,
                  fontSize: 18,
                  letterSpacing: 4,
                  fontFeatures: _tabular,
                ),
              ),
              const Spacer(),
              SizedBox(
                width: disc,
                height: disc,
                child: RotationTransition(
                  turns: _spin,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      CustomPaint(
                        size: Size.square(disc),
                        painter: _GroovePainter(),
                      ),
                      // Selo: a capa recortada em círculo.
                      _art(d, disc * 0.4, circle: true),
                      // Furo central.
                      Container(
                        width: disc * 0.03,
                        height: disc * 0.03,
                        decoration: const BoxDecoration(
                          color: Color(0xFF0A0A0A),
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              Text(
                d.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: _white,
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                d.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: d.accent, fontSize: 15),
              ),
              const SizedBox(height: 22),
              _Hairline(d: d),
              const SizedBox(height: 14),
              _Controls(d: d, accent: d.accent, gap: 28),
            ],
          ),
        ),
      ),
    );
  }
}

/// Disco: preto com sulcos finos e um reflexo largo e suave.
class _GroovePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF141414));
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7
      ..color = const Color(0x14FFFFFF);
    for (var rr = r * 0.24; rr < r * 0.97; rr += 3.2) {
      canvas.drawCircle(c, rr, groove);
    }
    // Reflexo: dois arcos opostos, como luz a bater no vinil.
    final sheen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.5
      ..shader = ui.Gradient.sweep(
        c,
        const [
          Color(0x00FFFFFF),
          Color(0x12FFFFFF),
          Color(0x00FFFFFF),
          Color(0x00FFFFFF),
          Color(0x12FFFFFF),
          Color(0x00FFFFFF),
        ],
        const [0.0, 0.12, 0.25, 0.5, 0.62, 0.75],
      );
    canvas.drawCircle(c, r * 0.68, sheen);
  }

  @override
  bool shouldRepaint(_GroovePainter old) => false;
}

// ============================================================
// 3. CARTAZ SUÍÇO
// ============================================================

class _Swiss extends StatelessWidget {
  const _Swiss({required this.d});
  final IdleData d;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final w = mq.size.width;
    const paper = Color(0xFFEDE9E1);
    const ink = Color(0xFF111111);
    final rule = Container(height: 1.2, color: ink);
    TextStyle small(Color c) => TextStyle(
      color: c,
      fontSize: 11,
      letterSpacing: 1.4,
      fontWeight: FontWeight.w600,
    );
    return ColoredBox(
      color: paper,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Capa sangrada até às bordas, sem cantos.
          SizedBox(
            width: w,
            height: w,
            child: d.song == null ? null : _ArtFill(songId: d.songId),
          ),
          Expanded(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                22,
                14,
                22,
                mq.padding.bottom + _hintSpace - 10,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        d.l10n.idleNowPlayingLabel.toUpperCase(),
                        style: small(ink),
                      ),
                      const Spacer(),
                      Text(
                        d.time,
                        style: small(ink).copyWith(fontFeatures: _tabular),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  rule,
                  const SizedBox(height: 10),
                  Expanded(
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.topLeft,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: w - 44),
                          child: Text(
                            d.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: ink,
                              fontSize: 40,
                              height: 1.0,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -1.2,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Text(
                    d.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: ink, fontSize: 16),
                  ),
                  const SizedBox(height: 10),
                  _Hairline(
                    d: d,
                    color: ink,
                    track: const Color(0x22000000),
                    label: const Color(0x99000000),
                    height: 3,
                  ),
                  const SizedBox(height: 8),
                  _Controls(
                    d: d,
                    ink: ink,
                    accent: ink,
                    main: 62,
                    side: 48,
                    playFirst: true,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// 4. SÓ A HORA
// ============================================================

class _Clock extends StatelessWidget {
  const _Clock({required this.d});
  final IdleData d;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final digits = TextStyle(
      fontSize: w * 0.5,
      height: 0.86,
      fontWeight: FontWeight.w100,
      letterSpacing: -w * 0.02,
      fontFeatures: _tabular,
    );
    return ColoredBox(
      color: Colors.black,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, _hintSpace),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(d.date, style: const TextStyle(color: _muted, fontSize: 14)),
              const Spacer(),
              Text(d.hh, style: digits.copyWith(color: _white)),
              Text(d.mm, style: digits.copyWith(color: d.accent)),
              const Spacer(),
              // A música é uma nota de rodapé.
              Row(
                children: [
                  _art(d, 44, radius: 4),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          d.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: _white, fontSize: 15),
                        ),
                        Text(
                          d.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: _muted, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  _Controls(d: d, accent: d.accent, main: 46, side: 38, gap: 4),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================
// 5. AURA
// ============================================================

class _Aura extends StatelessWidget {
  const _Aura({required this.d});
  final IdleData d;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final art = (w * 0.7).clamp(200.0, 360.0);
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Colors.black),
        if (d.song != null)
          ImageFiltered(
            imageFilter: ui.ImageFilter.blur(
              sigmaX: 60,
              sigmaY: 60,
              tileMode: TileMode.clamp,
            ),
            child: _ArtFill(songId: d.songId),
          ),
        // Véu: mais escuro em baixo, onde está o texto.
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x66000000), Color(0x99000000), Color(0xE6000000)],
            ),
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 28, 28, _hintSpace),
            child: Column(
              children: [
                Text(
                  d.time,
                  style: const TextStyle(
                    color: _white,
                    fontSize: 56,
                    fontWeight: FontWeight.w300,
                    fontFeatures: _tabular,
                  ),
                ),
                Text(
                  d.date,
                  style: const TextStyle(color: _muted, fontSize: 14),
                ),
                const Spacer(),
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x80000000),
                        blurRadius: 40,
                        offset: Offset(0, 20),
                      ),
                    ],
                  ),
                  child: _art(d, art, radius: 14),
                ),
                const Spacer(),
                Text(
                  d.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _white,
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  d.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _muted, fontSize: 15),
                ),
                const SizedBox(height: 20),
                _Hairline(d: d, color: _white),
                const SizedBox(height: 12),
                _Controls(d: d, gap: 30),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ============================================================
// 6. GALERIA
// ============================================================

class _Gallery extends StatelessWidget {
  const _Gallery({required this.d});
  final IdleData d;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final art = (w * 0.6).clamp(180.0, 320.0);
    const wall = Color(0xFF1A1816);
    const serif = 'serif';
    final album = d.song?.album ?? '';
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: wall),
        // Foco de luz de cima, a cair sobre a obra.
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0, -0.35),
              radius: 0.75,
              colors: [Color(0x2EFFF1DC), Color(0x00FFF1DC)],
            ),
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 24, 28, _hintSpace),
            child: Column(
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    d.time,
                    style: const TextStyle(
                      color: _muted,
                      fontSize: 16,
                      fontFamily: serif,
                      fontFeatures: _tabular,
                    ),
                  ),
                ),
                const Spacer(),
                // Moldura: madeira escura + passe-partout creme.
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: const BoxDecoration(
                    color: Color(0xFF2B2420),
                    boxShadow: [
                      BoxShadow(
                        color: Color(0xAA000000),
                        blurRadius: 30,
                        offset: Offset(0, 18),
                      ),
                    ],
                  ),
                  child: Container(
                    padding: EdgeInsets.all(art * 0.14),
                    color: const Color(0xFFF2EEE6),
                    child: _art(d, art, radius: 0),
                  ),
                ),
                const SizedBox(height: 40),
                // Legenda de museu: pequena, discreta, à esquerda.
                Container(
                  width: art + 12 + art * 0.28,
                  padding: const EdgeInsets.all(12),
                  decoration: const BoxDecoration(color: Color(0xFFF2EEE6)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        d.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF1A1816),
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        album.isEmpty || album == d.title
                            ? d.title
                            : '${d.title} — $album',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF1A1816),
                          fontSize: 13,
                          fontStyle: FontStyle.italic,
                          fontFamily: serif,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _Hairline(
                        d: d,
                        color: const Color(0xFF1A1816),
                        track: const Color(0x221A1816),
                        label: const Color(0x991A1816),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                _Controls(
                  d: d,
                  ink: const Color(0xFFF2EEE6),
                  accent: const Color(0xFFF2EEE6),
                  gap: 30,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ============================================================
// 7. ANEL
// ============================================================

class _Ring extends StatelessWidget {
  const _Ring({required this.d});
  final IdleData d;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final ring = (w * 0.8).clamp(240.0, 400.0);
    return ColoredBox(
      color: d.ground,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, _hintSpace),
          child: Column(
            children: [
              Text(
                d.time,
                style: const TextStyle(
                  color: _white,
                  fontSize: 44,
                  fontWeight: FontWeight.w300,
                  fontFeatures: _tabular,
                ),
              ),
              Text(d.date, style: const TextStyle(color: _muted, fontSize: 13)),
              const Spacer(),
              SizedBox(
                width: ring,
                height: ring,
                child: CustomPaint(
                  painter: _RingPainter(progress: d.progress, color: d.accent),
                  child: Center(child: _art(d, ring * 0.78, circle: true)),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '${d.position} / ${d.duration}',
                style: const TextStyle(
                  color: _faint,
                  fontSize: 12,
                  fontFeatures: _tabular,
                ),
              ),
              const Spacer(),
              Text(
                d.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: _white,
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                d.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: d.accent, fontSize: 15),
              ),
              const SizedBox(height: 18),
              _Controls(d: d, accent: d.accent, gap: 28),
            ],
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({required this.progress, required this.color});
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 - 4;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = const Color(0x1FFFFFFF),
    );
    final sweep = 2 * math.pi * progress.clamp(0.0, 1.0);
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r),
      -math.pi / 2,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
    // Ponto na ponta do arco.
    final a = -math.pi / 2 + sweep;
    canvas.drawCircle(
      c + Offset(math.cos(a), math.sin(a)) * r,
      6,
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress || old.color != color;
}

// ============================================================
// 8. DUAS METADES
// ============================================================

class _Split extends StatelessWidget {
  const _Split({required this.d});
  final IdleData d;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final w = mq.size.width;
    // Bloco na cor viva da capa; tinta preta ou branca, a que se ler melhor.
    final hsl = HSLColor.fromColor(d.vibrant);
    final block = hsl
        .withSaturation(hsl.saturation < 0.1 ? 0 : hsl.saturation.clamp(0.6, 1))
        .withLightness(0.5)
        .toColor();
    final ink = block.computeLuminance() > 0.3
        ? const Color(0xFF111111)
        : _white;
    final digits = TextStyle(
      color: ink,
      fontSize: w * 0.3,
      height: 0.9,
      fontWeight: FontWeight.w800,
      letterSpacing: -w * 0.012,
      fontFeatures: _tabular,
    );
    return ColoredBox(
      color: Colors.black,
      child: Column(
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ColoredBox(
                    color: block,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        18,
                        mq.padding.top + 24,
                        8,
                        18,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(d.hh, style: digits),
                          Text(d.mm, style: digits),
                          const Spacer(),
                          Text(
                            d.date,
                            style: TextStyle(
                              color: ink.withValues(alpha: 0.75),
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: d.song == null
                      ? const SizedBox()
                      : _ArtFill(songId: d.songId),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              22,
              20,
              22,
              mq.padding.bottom + _hintSpace,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  d.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _white,
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  d.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _muted, fontSize: 15),
                ),
                const SizedBox(height: 16),
                _Hairline(d: d, color: block),
                const SizedBox(height: 12),
                _Controls(d: d, accent: block, playFirst: true),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// 9. DUOTONE
// ============================================================

/// Mapeia a luminância da capa entre [dark] (sombras) e [light] (luzes).
ColorFilter _duotone(Color dark, Color light) {
  // Luminância (Rec. 709) → interpolação linear entre as duas cores.
  const lr = 0.2126, lg = 0.7152, lb = 0.0722;
  double ch(Color c, int i) => switch (i) {
    0 => c.r,
    1 => c.g,
    _ => c.b,
  };
  final m = <double>[];
  for (var i = 0; i < 3; i++) {
    final d0 = ch(dark, i), d1 = ch(light, i);
    final k = d1 - d0;
    m.addAll([lr * k, lg * k, lb * k, 0, d0 * 255]);
  }
  m.addAll([0, 0, 0, 1, 0]);
  return ColorFilter.matrix(m);
}

class _Duotone extends StatelessWidget {
  const _Duotone({required this.d});
  final IdleData d;

  @override
  Widget build(BuildContext context) {
    final hsl = HSLColor.fromColor(d.vibrant);
    final shadow = hsl
        .withLightness(0.08)
        .withSaturation((hsl.saturation * 0.8).clamp(0.0, 0.7))
        .toColor();
    final light = hsl
        .withLightness(0.68)
        .withSaturation(hsl.saturation < 0.1 ? 0 : hsl.saturation.clamp(0.6, 1))
        .toColor();
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: shadow),
        if (d.song != null)
          _ArtFill(songId: d.songId, colorFilter: _duotone(shadow, light)),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                shadow.withValues(alpha: 0.55),
                shadow.withValues(alpha: 0),
                shadow.withValues(alpha: 0.92),
              ],
              stops: const [0, 0.35, 0.75],
            ),
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(26, 24, 26, _hintSpace),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  d.time,
                  style: const TextStyle(
                    color: _white,
                    fontSize: 64,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -2,
                    fontFeatures: _tabular,
                  ),
                ),
                Text(
                  d.date,
                  style: const TextStyle(color: _muted, fontSize: 14),
                ),
                const Spacer(),
                Text(
                  d.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _white,
                    fontSize: 34,
                    height: 1.05,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.8,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  d.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: light, fontSize: 16),
                ),
                const SizedBox(height: 20),
                _Hairline(d: d, color: light),
                const SizedBox(height: 12),
                _Controls(d: d, accent: light, playFirst: true),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ============================================================
// 10. ALINHAMENTO
// ============================================================

class _Lineup extends StatelessWidget {
  const _Lineup({required this.d});
  final IdleData d;

  @override
  Widget build(BuildContext context) {
    TextStyle label() => const TextStyle(
      color: _faint,
      fontSize: 11,
      letterSpacing: 1.6,
      fontWeight: FontWeight.w600,
    );
    return ColoredBox(
      color: const Color(0xFF0C0C0C),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(26, 28, 26, _hintSpace),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    d.time,
                    style: const TextStyle(
                      color: _white,
                      fontSize: 52,
                      height: 1,
                      fontWeight: FontWeight.w300,
                      fontFeatures: _tabular,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        d.date,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: const TextStyle(color: _muted, fontSize: 13),
                      ),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Text(d.l10n.idleNowPlayingLabel.toUpperCase(), style: label()),
              const SizedBox(height: 12),
              Row(
                children: [
                  _art(d, 76, radius: 4),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          d.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: _white,
                            fontSize: 22,
                            height: 1.15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          d.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: d.accent, fontSize: 15),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _Hairline(d: d),
              if (d.next.isNotEmpty) ...[
                const SizedBox(height: 26),
                Text(d.l10n.idleUpNextLabel.toUpperCase(), style: label()),
                const SizedBox(height: 6),
                for (final (i, s) in d.next.indexed)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 28,
                          child: Text(
                            '${i + 1}'.padLeft(2, '0'),
                            style: const TextStyle(
                              color: _faint,
                              fontSize: 13,
                              fontFeatures: _tabular,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            '${s.title}  ·  ${s.artist}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            // Cada linha mais apagada: o que vem mais longe.
                            style: TextStyle(
                              color: Colors.white.withValues(
                                alpha: 0.8 - i * 0.15,
                              ),
                              fontSize: 15,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              const SizedBox(height: 22),
              _Controls(d: d, accent: d.accent, playFirst: true),
            ],
          ),
        ),
      ),
    );
  }
}
