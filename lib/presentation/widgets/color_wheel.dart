import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:constanza_player/core/theme/app_spacing.dart';
import 'package:constanza_player/l10n/gen/app_localizations.dart';

/// Disco cromático HSV: o ângulo é o matiz, a distância ao centro é a
/// saturação; o brilho fica num controlo à parte, por baixo.
///
/// Desenhado à mão (sem dependências): um SweepGradient com as cores do
/// arco-íris e um RadialGradient branco por cima para a saturação.
class ColorWheel extends StatefulWidget {
  const ColorWheel({
    super.key,
    required this.color,
    required this.onChanged,
    this.size = 240,
  });

  final HSVColor color;
  final ValueChanged<HSVColor> onChanged;
  final double size;

  /// Ponto do disco → (matiz, saturação). Público para os testes.
  static (double hue, double sat) hueSatAt(Offset p, double size) {
    final c = Offset(size / 2, size / 2);
    final d = p - c;
    var hue = math.atan2(d.dy, d.dx) * 180 / math.pi;
    if (hue < 0) hue += 360;
    final sat = (d.distance / (size / 2)).clamp(0.0, 1.0);
    return (hue, sat);
  }

  /// (matiz, saturação) → ponto do disco. Inverso de [hueSatAt].
  static Offset pointFor(double hue, double sat, double size) {
    final r = sat * size / 2;
    final a = hue * math.pi / 180;
    return Offset(size / 2 + r * math.cos(a), size / 2 + r * math.sin(a));
  }

  @override
  State<ColorWheel> createState() => _ColorWheelState();
}

class _ColorWheelState extends State<ColorWheel> {
  int _lastHapticHue = -1;

  void _pick(Offset local) {
    final (hue, sat) = ColorWheel.hueSatAt(local, widget.size);
    // Pequeno toque a cada 30° (os "gomos" do disco) — orienta sem olhar.
    final slice = hue ~/ 30;
    if (slice != _lastHapticHue) {
      _lastHapticHue = slice;
      HapticFeedback.selectionClick();
    }
    widget.onChanged(widget.color.withHue(hue).withSaturation(sat));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    final thumb = ColorWheel.pointFor(
      widget.color.hue,
      widget.color.saturation,
      s,
    );
    final value = widget.color.value;
    return Semantics(
      label: AppLocalizations.of(context).colorWheelTitle,
      child: GestureDetector(
        onPanDown: (d) => _pick(d.localPosition),
        onPanUpdate: (d) => _pick(d.localPosition),
        child: SizedBox.square(
          dimension: s,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              RepaintBoundary(
                child: CustomPaint(
                  size: Size.square(s),
                  painter: _WheelPainter(value),
                ),
              ),
              Positioned(
                left: thumb.dx - 14,
                top: thumb.dy - 14,
                child: IgnorePointer(
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: widget.color.toColor(),
                      border: Border.all(color: Colors.white, width: 3),
                      boxShadow: const [
                        BoxShadow(color: Color(0x66000000), blurRadius: 6),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WheelPainter extends CustomPainter {
  const _WheelPainter(this.value);
  final double value;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = SweepGradient(
          colors: [
            for (var h = 0; h <= 360; h += 30)
              HSVColor.fromAHSV(1, h % 360 * 1.0, 1, 1).toColor(),
          ],
        ).createShader(rect),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const RadialGradient(
          colors: [Colors.white, Color(0x00FFFFFF)],
        ).createShader(rect),
    );
    // Brilho: o disco escurece com o controlo de baixo.
    if (value < 1) {
      canvas.drawCircle(
        c,
        r,
        Paint()..color = Colors.black.withValues(alpha: 1 - value),
      );
    }
  }

  @override
  bool shouldRepaint(_WheelPainter old) => old.value != value;
}

/// Folha com o disco, o brilho e a pré-visualização. Devolve a cor
/// escolhida, ou `null` se fechar sem aplicar.
Future<Color?> showColorWheelSheet(
  BuildContext context, {
  required Color initial,
  String? title,
}) {
  final scheme = Theme.of(context).colorScheme;
  return showModalBottomSheet<Color>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: scheme.surfaceContainer,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppSpacing.radiusXl),
      ),
    ),
    builder: (_) => _ColorWheelSheet(initial: initial, title: title),
  );
}

class _ColorWheelSheet extends StatefulWidget {
  const _ColorWheelSheet({required this.initial, this.title});
  final Color initial;
  final String? title;

  @override
  State<_ColorWheelSheet> createState() => _ColorWheelSheetState();
}

class _ColorWheelSheetState extends State<_ColorWheelSheet> {
  // O brilho mínimo do controlo é 0,15: uma cor inicial mais escura (ex.:
  // #0A0A0A) ficaria fora do intervalo e o Slider rebentava.
  late HSVColor _hsv = () {
    final h = HSVColor.fromColor(widget.initial);
    return h.withValue(h.value.clamp(_minValue, 1.0));
  }();

  static const _minValue = 0.15;

  String get _hex {
    final v = _hsv.toColor().toARGB32() & 0xFFFFFF;
    return '#${v.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final color = _hsv.toColor();
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            widget.title ?? l10n.colorWheelTitle,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          ColorWheel(color: _hsv, onChanged: (c) => setState(() => _hsv = c)),
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              const Icon(Icons.brightness_6_rounded, size: 20),
              Expanded(
                child: Slider(
                  value: _hsv.value,
                  min: _minValue,
                  label: l10n.colorWheelBrightness,
                  onChanged: (v) => setState(() => _hsv = _hsv.withValue(v)),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.12),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                _hex,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const Spacer(),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(color),
                child: Text(l10n.colorWheelApply),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
