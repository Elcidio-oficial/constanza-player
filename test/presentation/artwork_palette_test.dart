// Paleta da capa (M3): croma em vez de saturação HSL, gradiente sem cores
// repetidas e com contraste WCAG AA para o texto branco.
import 'dart:typed_data';

import 'package:constanza_player/core/theme/color_contrast.dart';
import 'package:constanza_player/presentation/providers/artwork_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Capa 64×64 com faixas de cor nas proporções dadas.
Uint8List cover(List<(Color, double)> parts) {
  const n = 64 * 64;
  final out = Uint8List(n * 4);
  var i = 0;
  for (final (c, share) in parts) {
    final count = (n * share).round();
    for (var k = 0; k < count && i < n; k++, i++) {
      out[i * 4] = (c.r * 255).round();
      out[i * 4 + 1] = (c.g * 255).round();
      out[i * 4 + 2] = (c.b * 255).round();
      out[i * 4 + 3] = 255;
    }
  }
  return out;
}

double hue(Color c) => HSLColor.fromColor(c).hue;

void main() {
  group('ColorContrast', () {
    test('relação preto/branco é 21:1 e é simétrica', () {
      expect(
        ColorContrast.ratio(Colors.black, Colors.white),
        closeTo(21, 0.01),
      );
      expect(
        ColorContrast.ratio(Colors.white, Colors.black),
        ColorContrast.ratio(Colors.black, Colors.white),
      );
    });

    test(
      'inkOn escolhe a tinta com mais contraste (limite WCAG, não 0,30)',
      () {
        // Luminância ~0,25: o limite antigo (0,30) punha branco (3,5:1);
        // o preto dá mais de 5:1.
        const bg = Color(0xFF8C8C8C);
        expect(bg.computeLuminance(), inInclusiveRange(0.2, 0.3));
        final ink = ColorContrast.inkOn(bg);
        expect(ink.computeLuminance(), lessThan(0.1));
        expect(ColorContrast.ratio(bg, ink), greaterThan(4.5));
      },
    );

    test('croma de quase-preto é baixo (a saturação HSL não é)', () {
      const nearBlack = Color.fromARGB(255, 30, 15, 15);
      expect(HSLColor.fromColor(nearBlack).saturation, greaterThan(0.3));
      expect(ColorContrast.chroma(nearBlack), lessThan(0.10));
    });

    test('darkenFor atinge 4,5:1 e mantém o matiz', () {
      const yellow = Color(0xFFFFE135);
      final d = ColorContrast.darkenFor(yellow);
      expect(ColorContrast.ratio(d, Colors.white), greaterThanOrEqualTo(4.5));
      expect((hue(d) - hue(yellow)).abs(), lessThan(2));
      // Cor já legível fica intacta.
      const navy = Color(0xFF10204A);
      expect(ColorContrast.darkenFor(navy), navy);
    });
  });

  group('computeArtworkPalette', () {
    test('capa escura: a cor de destaque vence o fundo quase preto', () {
      // 88 % quase-preto avermelhado + 12 % azul vivo. Antes, os quase-pretos
      // contavam como "cor" e o resultado era castanho.
      final p = computeArtworkPalette(
        cover([
          (const Color.fromARGB(255, 30, 15, 15), 0.88),
          (const Color.fromARGB(255, 40, 90, 230), 0.12),
        ]),
      )!;
      expect(hue(p.vibrant), inInclusiveRange(210, 240));
    });

    test('capa a preto e branco dá paleta neutra', () {
      final p = computeArtworkPalette(
        cover([(const Color(0xFF111111), 0.6), (const Color(0xFFDDDDDD), 0.4)]),
      )!;
      for (final c in [p.dominant, p.vibrant, p.muted]) {
        expect(ColorContrast.chroma(c), lessThan(0.05));
      }
    });

    test('capa de duas cores: gradiente tem as duas, sem repetir', () {
      final p = computeArtworkPalette(
        cover([
          (const Color(0xFFD02030), 0.55),
          (const Color(0xFF2040D0), 0.45),
        ]),
      )!;
      final s = p.gradientStops();
      expect(s, hasLength(3));
      final hues = s.map(hue).toList();
      expect(hues.any((h) => h < 15 || h > 345), isTrue, reason: '$hues');
      expect(hues.any((h) => h > 215 && h < 245), isTrue, reason: '$hues');
      expect(s.toSet(), hasLength(3), reason: 'paragens repetidas');
    });
  });

  group('gradientStops', () {
    test('todas as paragens dão ≥ 4,5:1 com texto branco', () {
      for (final c in const [
        Color(0xFFFFE135), // amarelo
        Color(0xFFB6FF3B), // lima
        Color(0xFF7FE8FF), // ciano claro
        Color(0xFFFFFFFF), // branco
        Color(0xFF6C63FF), // violeta
      ]) {
        final p = ArtworkPalette(dominant: c, vibrant: c, muted: c);
        for (final s in p.gradientStops()) {
          expect(
            ColorContrast.ratio(s, Colors.white),
            greaterThanOrEqualTo(4.5),
            reason: '$c → $s',
          );
        }
      }
    });

    test('paleta de uma só cor não repete a mesma paragem', () {
      const c = Color(0xFF3060C0);
      final s = ArtworkPalette(
        dominant: c,
        vibrant: c,
        muted: c,
      ).gradientStops();
      expect(s.toSet(), hasLength(3));
    });
  });
}
