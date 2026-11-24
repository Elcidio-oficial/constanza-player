// Folha com os estilos de controlos (build/screens/controlos_*.png) e
// verificação das imagens geradas para os widgets do ecrã inicial.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:constanza_player/presentation/providers/control_style_provider.dart';
import 'package:constanza_player/presentation/widgets/controls/control_style.dart';

void main() {
  test('ordem dos estilos é estável (guardada por índice)', () {
    // Preferências, backups e widgets guardam o índice: só se acrescenta
    // no fim. Se este teste falhar, alguém reordenou ou removeu um estilo.
    expect(ControlStyle.values.map((s) => s.name).toList(), [
      'classic',
      'outline',
      'solid',
      'squircle',
      'capsule',
      'vinyl',
      'hifi',
      'ring',
      'pixel',
      'sketch',
      'glyph',
    ]);
  });

  test('imagens dos widgets: 4 por estilo, quadradas e não vazias', () async {
    final colors = ControlColors.of(
      const Color(0xFF6750A4),
      WidgetControlSync.inkFor(Brightness.dark),
    );
    for (final s in ControlStyle.values) {
      for (final g in ControlGlyph.values) {
        final png = await WidgetControlSync.renderPng(s, g, colors, 192);
        final codec = await ui.instantiateImageCodec(png);
        final img = (await codec.getNextFrame()).image;
        expect((img.width, img.height), (192, 192), reason: '$s $g');
        // Algum pixel opaco: o botão foi mesmo desenhado.
        final data = (await img.toByteData())!;
        var opaque = 0;
        for (var i = 3; i < data.lengthInBytes; i += 4) {
          if (data.getUint8(i) > 200) opaque++;
        }
        expect(opaque, greaterThan(150), reason: '$s $g vazio');
        img.dispose();
      }
    }
  });

  for (final dark in [false, true]) {
    test('folha de estilos ${dark ? 'escura' : 'clara'}', () async {
      const cell = 260.0;
      const cols = 2;
      final rows = (ControlStyle.values.length / cols).ceil();
      final bg = dark ? const Color(0xFF1D1B21) : const Color(0xFFF6F3FA);
      final ink = dark ? const Color(0xFFEDE9F2) : const Color(0xFF1C1B20);
      final colors = ControlColors.of(
        dark ? const Color(0xFFCFBCFF) : const Color(0xFF6750A4),
        ink,
      );
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(
        Rect.fromLTWH(0, 0, cell * cols, cell * 0.55 * rows),
        Paint()..color = bg,
      );
      for (final (i, s) in ControlStyle.values.indexed) {
        final ox = (i % cols) * cell;
        final oy = (i ~/ cols) * cell * 0.55;
        void draw(ControlGlyph g, double x, double size) {
          canvas.save();
          canvas.translate(ox + x, oy + (cell * 0.55 - size) / 2);
          ControlPainter(
            style: s,
            glyph: g,
            colors: colors,
          ).paint(canvas, Size.square(size));
          canvas.restore();
        }

        draw(ControlGlyph.previous, 30, 56);
        draw(i.isEven ? ControlGlyph.play : ControlGlyph.pause, 95, 80);
        draw(ControlGlyph.next, 184, 56);
      }
      final pic = recorder.endRecording();
      final img = await pic.toImage(
        (cell * cols).toInt(),
        (cell * 0.55 * rows).toInt(),
      );
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      Directory('build/screens').createSync(recursive: true);
      File(
        'build/screens/controlos_${dark ? 'escuro' : 'claro'}.png',
      ).writeAsBytesSync(png!.buffer.asUint8List());
    });
  }
}
