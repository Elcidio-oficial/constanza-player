import 'package:material_ui/material_ui.dart';

import 'package:constanza_player/core/theme/color_contrast.dart';
import 'package:constanza_player/presentation/providers/artwork_provider.dart';

/// "Chão" do ecrã de letras: o que fica por baixo da cena animada.
///
/// O nome é guardado nas preferências — não renomear.
enum LyricsGround {
  /// Capa desfocada com véu (comportamento clássico).
  artwork,

  /// Capa desfocada com um gradiente das cores dela por cima.
  cover,

  /// Um dos gradientes da coleção.
  preset,

  /// Gradiente de duas cores escolhidas no disco cromático.
  custom,
}

/// Coleção de gradientes (diagonal, canto superior esquerdo → inferior
/// direito). 8 vivos e 8 profundos; nenhum repete matiz e intensidade.
abstract final class LyricsGradients {
  static const vivid = <List<int>>[
    [0xFF0A7CFF, 0xFF1F3BE0, 0xFF1A0566], // Safira
    [0xFF00D2E0, 0xFF0563B8, 0xFF061A48], // Oceano
    [0xFF9B2CFF, 0xFF5A0FA8, 0xFF1E0026], // Ametista
    [0xFF00E58C, 0xFF02704E, 0xFF04161A], // Esmeralda
    [0xFFFF8A3D, 0xFFE8104F, 0xFF4A0018], // Pôr do sol
    [0xFFFF0AA6, 0xFF80006A, 0xFF1A0030], // Magenta
    [0xFF12F0F0, 0xFF087A90, 0xFF062035], // Laguna
    [0xFF0A84FF, 0xFF001A80, 0xFF000022], // Elétrico
  ];

  static const deep = <List<int>>[
    [0xFF000A24, 0xFF101A60, 0xFF3038C0], // Meia-noite
    [0xFF01202C, 0xFF013A58, 0xFF004C8C], // Petróleo
    [0xFF1E0420, 0xFF4A1450, 0xFF8A2C8A], // Ameixa
    [0xFF001410, 0xFF00402E, 0xFF00905E], // Floresta
    [0xFF121418, 0xFF2A3038, 0xFF5E6878], // Grafite
    [0xFF2A0010, 0xFF5A0018, 0xFF9A0A2A], // Vinho
    [0xFF0A1626, 0xFF243650, 0xFF6E809E], // Aço
    [0xFF140A08, 0xFF402214, 0xFFA0623A], // Cacau
  ];

  static const all = [...vivid, ...deep];

  /// Contraste mínimo com o texto branco: 3:1 é o AA para texto grande
  /// (as letras têm ≥ 24 px em negrito). Os vivos claros são escurecidos
  /// só o necessário, mantendo o matiz.
  static const minContrast = 3.0;

  static List<Color> legible(Iterable<Color> colors) => [
    for (final c in colors) ColorContrast.darkenFor(c, target: minContrast),
  ];

  static List<Color> preset(int index) =>
      legible(all[index.clamp(0, all.length - 1)].map(Color.new));
}

/// Cores do chão para o estado atual, já legíveis com texto branco.
/// `null` = chão clássico (capa + véu, segue o tema).
List<Color>? lyricsGroundColors({
  required LyricsGround ground,
  required int preset,
  required int customA,
  required int customB,
  ArtworkPalette? palette,
}) => switch (ground) {
  LyricsGround.artwork => null,
  LyricsGround.cover => LyricsGradients.legible(
    (palette ?? ArtworkPalette.fallback).gradientStops(),
  ),
  LyricsGround.preset => LyricsGradients.preset(preset),
  LyricsGround.custom => LyricsGradients.legible([
    Color(customA),
    Color(customB),
  ]),
};
