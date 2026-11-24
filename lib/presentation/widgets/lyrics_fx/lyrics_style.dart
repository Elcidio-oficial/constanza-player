import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'lyrics_backdrop.dart';
import 'lyrics_grounds.dart';

/// Como as linhas se movem no ecrã de letras (só lá — Modo Carro e poster
/// de partilha têm o seu próprio desenho).
enum LyricsMotion {
  /// A linha cantada cresce e acende; as outras esmaecem pela distância.
  smooth,

  /// A linha cantada salta para a frente com mola.
  pop,

  /// Profundidade de campo: quanto mais longe, mais desfocada.
  focus,

  /// As linhas giram num cilindro, como um seletor de relógio.
  wheel,

  /// Escada: as linhas afastam-se para o lado conforme a distância.
  cascade,

  /// As próximas linhas sobem em onda, uma de cada vez.
  tide,

  /// Palco escuro, só a linha cantada sob a luz.
  spotlight,

  /// A linha cantada desvela-se da esquerda para a direita, a desfocar-se para nítida.
  reveal,

  /// A linha cantada respira com a energia real da música.
  pulse,

  /// Sem movimento: só o destaque.
  still,
}

/// O que acontece DENTRO do texto da linha cantada.
enum LyricsEffect {
  /// Cor de foco plana.
  solid,

  /// Enche da esquerda para a direita enquanto é cantada.
  karaoke,

  /// Halo de luz que respira.
  glow,

  /// Um reflexo de luz atravessa o texto.
  shimmer,

  /// As palavras acendem uma a uma, a subir ligeiramente.
  words,
}

/// De onde vem a cor de foco.
enum LyricsColorMode { theme, artwork, custom }

@immutable
class LyricsStyle {
  const LyricsStyle({
    this.motion = LyricsMotion.smooth,
    this.effect = LyricsEffect.solid,
    this.colorMode = LyricsColorMode.artwork,
    this.customColor = 0xFFFFC857,
    this.showGaps = true,
    this.backdrop = LyricsBackdrop.bubbles,
    this.ground = LyricsGround.artwork,
    this.groundPreset = 0,
    this.groundA = 0xFF9B2CFF,
    this.groundB = 0xFF0A1626,
  });

  final LyricsMotion motion;
  final LyricsEffect effect;
  final LyricsColorMode colorMode;
  final int customColor;

  /// Mostra o indicador de pausa instrumental entre linhas distantes.
  final bool showGaps;

  /// Cena animada atrás da letra.
  final LyricsBackdrop backdrop;

  /// Chão por baixo da cena: capa, capa + cor, gradiente ou personalizado.
  final LyricsGround ground;

  /// Índice em [LyricsGradients.all] (quando [ground] é preset).
  final int groundPreset;

  /// As duas cores do gradiente personalizado (ARGB).
  final int groundA, groundB;

  /// Paleta curada para a cor personalizada — tons que funcionam tanto no
  /// claro como no escuro depois do ajuste de contraste.
  static const swatches = <int>[
    0xFFFFC857, // âmbar
    0xFFFF6B6B, // coral
    0xFFFF5FA2, // rosa
    0xFFB388FF, // lavanda
    0xFF5B8CFF, // azul
    0xFF2EC4B6, // turquesa
    0xFF7BD389, // menta
    0xFFF4F1EA, // marfim
  ];

  LyricsStyle copyWith({
    LyricsMotion? motion,
    LyricsEffect? effect,
    LyricsColorMode? colorMode,
    int? customColor,
    bool? showGaps,
    LyricsBackdrop? backdrop,
    LyricsGround? ground,
    int? groundPreset,
    int? groundA,
    int? groundB,
  }) => LyricsStyle(
    motion: motion ?? this.motion,
    effect: effect ?? this.effect,
    colorMode: colorMode ?? this.colorMode,
    customColor: customColor ?? this.customColor,
    showGaps: showGaps ?? this.showGaps,
    backdrop: backdrop ?? this.backdrop,
    ground: ground ?? this.ground,
    groundPreset: groundPreset ?? this.groundPreset,
    groundA: groundA ?? this.groundA,
    groundB: groundB ?? this.groundB,
  );

  /// Cor de foco final, já legível sobre o fundo atual.
  Color resolveFocus(ColorScheme scheme, {Color? artwork}) {
    final dark = scheme.brightness == Brightness.dark;
    final Color base = switch (colorMode) {
      LyricsColorMode.theme => scheme.onSurface,
      LyricsColorMode.artwork => artwork ?? scheme.onSurface,
      LyricsColorMode.custom => Color(customColor),
    };
    if (colorMode == LyricsColorMode.theme) return base;
    return ensureContrast(base, dark: dark);
  }

  /// Puxa a luminosidade para uma faixa legível: clara no escuro, escura no
  /// claro. Mantém matiz e saturação — a cor continua "a mesma".
  static Color ensureContrast(Color c, {required bool dark}) {
    final hsl = HSLColor.fromColor(c);
    final l = dark
        ? hsl.lightness.clamp(0.66, 0.92)
        : hsl.lightness.clamp(0.22, 0.42);
    // Cores muito saturadas e claras no escuro "vibram"; suaviza um pouco.
    final s = dark ? hsl.saturation.clamp(0.0, 0.85) : hsl.saturation;
    return hsl
        .withLightness(l.toDouble())
        .withSaturation(s.toDouble())
        .toColor();
  }
}

class LyricsStyleNotifier extends StateNotifier<LyricsStyle> {
  LyricsStyleNotifier() : super(const LyricsStyle()) {
    _load();
  }

  static const _kMotion = 'lyrics_motion_v1';
  static const _kEffect = 'lyrics_effect_v1';
  static const _kColorMode = 'lyrics_color_mode_v1';
  static const _kColor = 'lyrics_color_v1';
  static const _kGaps = 'lyrics_gaps_v1';
  static const _kBackdrop = 'lyrics_backdrop_v1';
  static const _kGround = 'lyrics_ground_v1';
  static const _kGroundPreset = 'lyrics_ground_preset_v1';
  static const _kGroundA = 'lyrics_ground_a_v1';
  static const _kGroundB = 'lyrics_ground_b_v1';

  /// Chaves guardadas (o backup inclui-as).
  static const prefKeys = [
    _kMotion,
    _kEffect,
    _kColorMode,
    _kColor,
    _kGaps,
    _kBackdrop,
    _kGround,
    _kGroundPreset,
    _kGroundA,
    _kGroundB,
  ];

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    T pick<T extends Enum>(List<T> values, String? name, T fallback) =>
        values.firstWhere((v) => v.name == name, orElse: () => fallback);
    state = LyricsStyle(
      motion: pick(
        LyricsMotion.values,
        p.getString(_kMotion),
        LyricsMotion.smooth,
      ),
      effect: pick(
        LyricsEffect.values,
        p.getString(_kEffect),
        LyricsEffect.solid,
      ),
      colorMode: pick(
        LyricsColorMode.values,
        p.getString(_kColorMode),
        LyricsColorMode.artwork,
      ),
      customColor: p.getInt(_kColor) ?? const LyricsStyle().customColor,
      showGaps: p.getBool(_kGaps) ?? true,
      backdrop: pick(
        LyricsBackdrop.values,
        p.getString(_kBackdrop),
        LyricsBackdrop.bubbles,
      ),
      ground: pick(
        LyricsGround.values,
        p.getString(_kGround),
        LyricsGround.artwork,
      ),
      groundPreset: (p.getInt(_kGroundPreset) ?? 0).clamp(
        0,
        LyricsGradients.all.length - 1,
      ),
      groundA: p.getInt(_kGroundA) ?? const LyricsStyle().groundA,
      groundB: p.getInt(_kGroundB) ?? const LyricsStyle().groundB,
    );
  }

  Future<void> update(LyricsStyle next) async {
    state = next;
    final p = await SharedPreferences.getInstance();
    await p.setString(_kMotion, next.motion.name);
    await p.setString(_kEffect, next.effect.name);
    await p.setString(_kColorMode, next.colorMode.name);
    await p.setInt(_kColor, next.customColor);
    await p.setBool(_kGaps, next.showGaps);
    await p.setString(_kBackdrop, next.backdrop.name);
    await p.setString(_kGround, next.ground.name);
    await p.setInt(_kGroundPreset, next.groundPreset);
    await p.setInt(_kGroundA, next.groundA);
    await p.setInt(_kGroundB, next.groundB);
  }
}

final lyricsStyleProvider =
    StateNotifierProvider<LyricsStyleNotifier, LyricsStyle>(
      (ref) => LyricsStyleNotifier(),
    );
