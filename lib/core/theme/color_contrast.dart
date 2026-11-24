import 'package:material_ui/material_ui.dart';

/// Contraste e ajuste de cores segundo a WCAG 2.x.
///
/// Usado para garantir que o texto sobre fundos tirados da capa (Now
/// Playing, letras) fica legível sem mudar a "identidade" da cor: só a
/// luminosidade é mexida, matiz e saturação ficam.
abstract final class ColorContrast {
  /// Relação de contraste WCAG entre duas cores (1–21).
  static double ratio(Color a, Color b) {
    final la = a.computeLuminance(), lb = b.computeLuminance();
    final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
    return (hi + 0.05) / (lo + 0.05);
  }

  /// Preto ou branco, o que tiver mais contraste com [bg].
  static Color inkOn(
    Color bg, {
    Color dark = const Color(0xFF141414),
    Color light = Colors.white,
  }) => ratio(bg, dark) >= ratio(bg, light) ? dark : light;

  /// Croma (0–1): quão "colorida" é a cor, independentemente da luz.
  ///
  /// Ao contrário da saturação HSL, que chega a 100 % em quase-pretos e
  /// quase-brancos, o croma de um castanho quase preto é baixo.
  static double chroma(Color c) {
    final r = c.r, g = c.g, b = c.b;
    final mx = r > g ? (r > b ? r : b) : (g > b ? g : b);
    final mn = r < g ? (r < b ? r : b) : (g < b ? g : b);
    return mx - mn;
  }

  /// Escurece [c] (mantendo matiz e saturação) até ter pelo menos [target]
  /// de contraste com [text]. Se já tiver, devolve [c] intacta.
  static Color darkenFor(
    Color c, {
    Color text = Colors.white,
    double target = 4.5,
  }) {
    if (ratio(c, text) >= target) return c;
    final hsl = HSLColor.fromColor(c);
    // Pesquisa binária na luminosidade: 12 passos dão < 0,0003 de erro.
    var lo = 0.0, hi = hsl.lightness;
    for (var i = 0; i < 12; i++) {
      final mid = (lo + hi) / 2;
      if (ratio(hsl.withLightness(mid).toColor(), text) >= target) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return hsl.withLightness(lo).toColor();
  }

  /// Diferença de matiz em graus (0–180).
  static double hueDistance(Color a, Color b) {
    final d = (HSLColor.fromColor(a).hue - HSLColor.fromColor(b).hue).abs();
    return d > 180 ? 360 - d : d;
  }
}
