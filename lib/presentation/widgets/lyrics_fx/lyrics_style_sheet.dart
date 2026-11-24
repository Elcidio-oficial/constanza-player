import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:constanza_player/core/theme/app_spacing.dart';
import 'package:constanza_player/l10n/gen/app_localizations.dart';
import 'package:constanza_player/presentation/providers/artwork_provider.dart';

import 'package:constanza_player/presentation/widgets/color_wheel.dart';

import 'lyric_line_fx.dart';
import 'lyrics_backdrop.dart';
import 'lyrics_grounds.dart';
import 'lyrics_style.dart';

/// Esquema escuro usado sobre os chãos em gradiente: o texto da letra fica
/// claro mesmo com a app no tema claro (os gradientes são escuros).
ColorScheme lyricsDarkScheme(ColorScheme base) =>
    base.brightness == Brightness.dark
    ? base
    : ColorScheme.fromSeed(
        seedColor: base.primary,
        brightness: Brightness.dark,
      );

/// Miniatura de um chão (gradiente), para escolher vendo.
class _GroundTile extends StatelessWidget {
  const _GroundTile({
    required this.colors,
    required this.selected,
    required this.accent,
    required this.onTap,
    this.label,
    this.icon,
  });

  final List<Color> colors;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;
  final String? label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            width: 64,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: colors.length == 1 ? [colors[0], colors[0]] : colors,
              ),
              border: Border.all(
                color: selected
                    ? accent
                    : scheme.onSurface.withValues(alpha: 0.08),
                width: selected ? 2.5 : 1,
              ),
            ),
            padding: const EdgeInsets.all(6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (icon != null) Icon(icon, size: 18, color: Colors.white70),
                if (label != null)
                  Text(
                    label!,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 10.5,
                      height: 1.1,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      shadows: [Shadow(color: Colors.black54, blurRadius: 4)],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Abre o seletor de estilo das letras (Definições e ecrã de letras).
Future<void> showLyricsStyleSheet(BuildContext context) {
  final colors = Theme.of(context).colorScheme;
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: colors.surfaceContainer,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppSpacing.radiusXl),
      ),
    ),
    builder: (_) => const _LyricsStyleSheet(),
  );
}

String lyricsMotionLabel(AppLocalizations l10n, LyricsMotion m) => switch (m) {
  LyricsMotion.smooth => l10n.lyricsMotionSmooth,
  LyricsMotion.pop => l10n.lyricsMotionPop,
  LyricsMotion.focus => l10n.lyricsMotionFocus,
  LyricsMotion.wheel => l10n.lyricsMotionWheel,
  LyricsMotion.cascade => l10n.lyricsMotionCascade,
  LyricsMotion.tide => l10n.lyricsMotionTide,
  LyricsMotion.spotlight => l10n.lyricsMotionSpotlight,
  LyricsMotion.reveal => l10n.lyricsMotionReveal,
  LyricsMotion.pulse => l10n.lyricsMotionPulse,
  LyricsMotion.still => l10n.lyricsMotionStill,
};

String lyricsEffectLabel(AppLocalizations l10n, LyricsEffect e) => switch (e) {
  LyricsEffect.solid => l10n.lyricsEffectSolid,
  LyricsEffect.karaoke => l10n.lyricsEffectKaraoke,
  LyricsEffect.glow => l10n.lyricsEffectGlow,
  LyricsEffect.shimmer => l10n.lyricsEffectShimmer,
  LyricsEffect.words => l10n.lyricsEffectWords,
};

String lyricsMotionDesc(AppLocalizations l10n, LyricsMotion m) => switch (m) {
  LyricsMotion.smooth => l10n.lyricsMotionSmoothDesc,
  LyricsMotion.pop => l10n.lyricsMotionPopDesc,
  LyricsMotion.focus => l10n.lyricsMotionFocusDesc,
  LyricsMotion.wheel => l10n.lyricsMotionWheelDesc,
  LyricsMotion.cascade => l10n.lyricsMotionCascadeDesc,
  LyricsMotion.tide => l10n.lyricsMotionTideDesc,
  LyricsMotion.spotlight => l10n.lyricsMotionSpotlightDesc,
  LyricsMotion.reveal => l10n.lyricsMotionRevealDesc,
  LyricsMotion.pulse => l10n.lyricsMotionPulseDesc,
  LyricsMotion.still => l10n.lyricsMotionStillDesc,
};

String lyricsEffectDesc(AppLocalizations l10n, LyricsEffect e) => switch (e) {
  LyricsEffect.solid => l10n.lyricsEffectSolidDesc,
  LyricsEffect.karaoke => l10n.lyricsEffectKaraokeDesc,
  LyricsEffect.glow => l10n.lyricsEffectGlowDesc,
  LyricsEffect.shimmer => l10n.lyricsEffectShimmerDesc,
  LyricsEffect.words => l10n.lyricsEffectWordsDesc,
};

/// Frase que explica a opção escolhida, com troca animada.
class _Explain extends StatelessWidget {
  const _Explain(this.text, this.accent);
  final String text;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        transitionBuilder: (c, a) => FadeTransition(opacity: a, child: c),
        child: Row(
          key: ValueKey(text),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 6, right: 8),
              child: Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: accent,
                ),
              ),
            ),
            Expanded(
              child: Text(
                text,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Cores das cenas de fundo a partir da capa, em tons médios e saturados
/// (nem lama escura no claro, nem neon no escuro).
BackdropColors lyricsBackdropColors(ArtworkPalette? p, ColorScheme s) {
  final dark = s.brightness == Brightness.dark;
  Color tune(Color c) {
    final h = HSLColor.fromColor(c);
    return h
        .withLightness(
          dark ? h.lightness.clamp(0.42, 0.62) : h.lightness.clamp(0.5, 0.68),
        )
        .withSaturation(h.saturation.clamp(0.35, 0.9))
        .toColor();
  }

  return BackdropColors(
    tune(p?.vibrant ?? s.primary),
    tune(p?.secondary ?? p?.muted ?? s.tertiary),
    tune(p?.tertiary ?? p?.dominant ?? s.secondary),
    dark: dark,
  );
}

String lyricsBackdropLabel(AppLocalizations l, LyricsBackdrop b) => switch (b) {
  LyricsBackdrop.none => l.lyricsBackdropNone,
  LyricsBackdrop.bubbles => l.lyricsBackdropBubbles,
  LyricsBackdrop.beams => l.lyricsBackdropBeams,
  LyricsBackdrop.lava => l.lyricsBackdropLava,
  LyricsBackdrop.silk => l.lyricsBackdropSilk,
  LyricsBackdrop.vinyl => l.lyricsBackdropVinyl,
  LyricsBackdrop.skyline => l.lyricsBackdropSkyline,
  LyricsBackdrop.constellation => l.lyricsBackdropConstellation,
  LyricsBackdrop.ripples => l.lyricsBackdropRipples,
  LyricsBackdrop.horizon => l.lyricsBackdropHorizon,
  LyricsBackdrop.paper => l.lyricsBackdropPaper,
  LyricsBackdrop.prism => l.lyricsBackdropPrism,
};

String lyricsBackdropDesc(AppLocalizations l, LyricsBackdrop b) => switch (b) {
  LyricsBackdrop.none => l.lyricsBackdropNoneDesc,
  LyricsBackdrop.bubbles => l.lyricsBackdropBubblesDesc,
  LyricsBackdrop.beams => l.lyricsBackdropBeamsDesc,
  LyricsBackdrop.lava => l.lyricsBackdropLavaDesc,
  LyricsBackdrop.silk => l.lyricsBackdropSilkDesc,
  LyricsBackdrop.vinyl => l.lyricsBackdropVinylDesc,
  LyricsBackdrop.skyline => l.lyricsBackdropSkylineDesc,
  LyricsBackdrop.constellation => l.lyricsBackdropConstellationDesc,
  LyricsBackdrop.ripples => l.lyricsBackdropRipplesDesc,
  LyricsBackdrop.horizon => l.lyricsBackdropHorizonDesc,
  LyricsBackdrop.paper => l.lyricsBackdropPaperDesc,
  LyricsBackdrop.prism => l.lyricsBackdropPrismDesc,
};

/// Miniatura viva de uma cena, para escolher vendo.
class _BackdropTile extends StatelessWidget {
  const _BackdropTile({
    required this.kind,
    required this.label,
    required this.colors,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final LyricsBackdrop kind;
  final String label;
  final BackdropColors colors;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 92,
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 240),
              height: 116,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                color: scheme.surface,
                border: Border.all(
                  color: selected
                      ? accent
                      : scheme.onSurface.withValues(alpha: 0.08),
                  width: selected ? 2 : 1,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: kind == LyricsBackdrop.none
                  ? Icon(
                      Icons.block_rounded,
                      color: scheme.onSurface.withValues(alpha: 0.3),
                    )
                  : LyricsBackdropView(
                      kind: kind,
                      colors: colors,
                      animate: selected,
                    ),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: scheme.onSurface.withValues(alpha: selected ? 1 : 0.65),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

IconData _motionIcon(LyricsMotion m) => switch (m) {
  LyricsMotion.smooth => Icons.gesture_rounded,
  LyricsMotion.pop => Icons.bubble_chart_rounded,
  LyricsMotion.focus => Icons.center_focus_strong_rounded,
  LyricsMotion.wheel => Icons.threesixty_rounded,
  LyricsMotion.cascade => Icons.stairs_rounded,
  LyricsMotion.tide => Icons.waves_rounded,
  LyricsMotion.spotlight => Icons.highlight_rounded,
  LyricsMotion.reveal => Icons.auto_fix_high_rounded,
  LyricsMotion.pulse => Icons.graphic_eq_rounded,
  LyricsMotion.still => Icons.horizontal_rule_rounded,
};

IconData _effectIcon(LyricsEffect e) => switch (e) {
  LyricsEffect.solid => Icons.format_color_fill_rounded,
  LyricsEffect.karaoke => Icons.mic_external_on_rounded,
  LyricsEffect.glow => Icons.light_mode_rounded,
  LyricsEffect.shimmer => Icons.auto_awesome_rounded,
  LyricsEffect.words => Icons.short_text_rounded,
};

class _LyricsStyleSheet extends ConsumerWidget {
  const _LyricsStyleSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final style = ref.watch(lyricsStyleProvider);
    final artwork = ref.watch(artworkPaletteProvider)?.vibrant;
    final notifier = ref.read(lyricsStyleProvider.notifier);
    void set(LyricsStyle s) {
      HapticFeedback.selectionClick();
      notifier.update(s);
    }

    final palette = ref.watch(artworkPaletteProvider);
    final ground = lyricsGroundColors(
      ground: style.ground,
      preset: style.groundPreset,
      customA: style.groundA,
      customB: style.groundB,
      palette: palette,
    );
    // Sobre um chão em gradiente a letra é sempre clara (esquema escuro).
    final focus = style.resolveFocus(
      ground == null ? colors : lyricsDarkScheme(colors),
      artwork: artwork,
    );
    final bdColors = lyricsBackdropColors(palette, colors);
    Future<void> pickGround(bool top) async {
      final c = await showColorWheelSheet(
        context,
        initial: Color(top ? style.groundA : style.groundB),
        title: top ? l10n.lyricsGroundColorA : l10n.lyricsGroundColorB,
      );
      if (c == null) return;
      final v = c.toARGB32();
      set(
        style.copyWith(
          ground: LyricsGround.custom,
          groundA: top ? v : null,
          groundB: top ? null : v,
        ),
      );
    }

    final customColorIsFree =
        style.colorMode == LyricsColorMode.custom &&
        !LyricsStyle.swatches.contains(style.customColor);
    final label = theme.textTheme.labelMedium?.copyWith(
      color: colors.onSurface.withValues(alpha: 0.55),
      fontWeight: FontWeight.w700,
      letterSpacing: 1.1,
    );

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.9,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: AppSpacing.sm),
          Container(
            width: 32,
            height: 4,
            decoration: BoxDecoration(
              color: colors.outline.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.lg,
              AppSpacing.sm,
            ),
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    l10n.lyricsStyleTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Pré-visualização fixa no topo: o efeito muda enquanto se escolhe.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: _LivePreview(
              style: style,
              focus: focus,
              backdrop: bdColors,
              ground: ground,
            ),
          ),
          Flexible(
            // A lista desvanece junto à pré-visualização em vez de ser
            // cortada a seco por baixo dela ao rolar.
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (r) => LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: const [Colors.transparent, Colors.black, Colors.black],
                stops: [0, (24 / r.height).clamp(0.0, 0.2), 1],
              ).createShader(r),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  28,
                  AppSpacing.md,
                  AppSpacing.lg,
                ),
                children: [
                  Text(l10n.lyricsStyleMotion.toUpperCase(), style: label),
                  const SizedBox(height: AppSpacing.sm),
                  GridView.count(
                    crossAxisCount: 5,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 0.82,
                    children: [
                      for (final m in LyricsMotion.values)
                        _OptionTile(
                          icon: _motionIcon(m),
                          label: lyricsMotionLabel(l10n, m),
                          selected: style.motion == m,
                          accent: focus,
                          onTap: () => set(style.copyWith(motion: m)),
                        ),
                    ],
                  ),
                  _Explain(lyricsMotionDesc(l10n, style.motion), focus),
                  const SizedBox(height: AppSpacing.lg),
                  Text(l10n.lyricsStyleEffect.toUpperCase(), style: label),
                  const SizedBox(height: AppSpacing.sm),
                  GridView.count(
                    crossAxisCount: 5,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 0.82,
                    children: [
                      for (final e in LyricsEffect.values)
                        _OptionTile(
                          icon: _effectIcon(e),
                          label: lyricsEffectLabel(l10n, e),
                          selected: style.effect == e,
                          accent: focus,
                          onTap: () => set(style.copyWith(effect: e)),
                        ),
                    ],
                  ),
                  _Explain(lyricsEffectDesc(l10n, style.effect), focus),
                  const SizedBox(height: AppSpacing.lg),
                  Text(l10n.lyricsStyleBackdrop.toUpperCase(), style: label),
                  const SizedBox(height: AppSpacing.sm),
                  SizedBox(
                    height: 140,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: LyricsBackdrop.values.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 10),
                      itemBuilder: (_, i) {
                        final b = LyricsBackdrop.values[i];
                        return _BackdropTile(
                          kind: b,
                          label: lyricsBackdropLabel(l10n, b),
                          colors: bdColors,
                          selected: style.backdrop == b,
                          accent: focus,
                          onTap: () => set(style.copyWith(backdrop: b)),
                        );
                      },
                    ),
                  ),
                  _Explain(lyricsBackdropDesc(l10n, style.backdrop), focus),
                  const SizedBox(height: AppSpacing.lg),
                  Text(l10n.lyricsGroundTitle.toUpperCase(), style: label),
                  const SizedBox(height: AppSpacing.sm),
                  SizedBox(
                    height: 100,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        _GroundTile(
                          label: l10n.lyricsGroundArtwork,
                          colors: [colors.surface, colors.surfaceContainerHigh],
                          icon: Icons.album_rounded,
                          selected: style.ground == LyricsGround.artwork,
                          accent: focus,
                          onTap: () =>
                              set(style.copyWith(ground: LyricsGround.artwork)),
                        ),
                        _GroundTile(
                          label: l10n.lyricsGroundCover,
                          colors: lyricsGroundColors(
                            ground: LyricsGround.cover,
                            preset: 0,
                            customA: 0,
                            customB: 0,
                            palette: palette,
                          )!,
                          icon: Icons.album_rounded,
                          selected: style.ground == LyricsGround.cover,
                          accent: focus,
                          onTap: () =>
                              set(style.copyWith(ground: LyricsGround.cover)),
                        ),
                        for (var i = 0; i < LyricsGradients.all.length; i++)
                          _GroundTile(
                            colors: LyricsGradients.preset(i),
                            selected:
                                style.ground == LyricsGround.preset &&
                                style.groundPreset == i,
                            accent: focus,
                            onTap: () => set(
                              style.copyWith(
                                ground: LyricsGround.preset,
                                groundPreset: i,
                              ),
                            ),
                          ),
                        _GroundTile(
                          label: l10n.lyricsGroundCustom,
                          colors: LyricsGradients.legible([
                            Color(style.groundA),
                            Color(style.groundB),
                          ]),
                          icon: Icons.palette_rounded,
                          selected: style.ground == LyricsGround.custom,
                          accent: focus,
                          onTap: () => style.ground == LyricsGround.custom
                              ? pickGround(true)
                              : set(
                                  style.copyWith(ground: LyricsGround.custom),
                                ),
                        ),
                      ],
                    ),
                  ),
                  if (style.ground == LyricsGround.custom) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        _ColorChip(
                          label: l10n.lyricsGroundColorA,
                          color: Color(style.groundA),
                          icon: Icons.colorize_rounded,
                          selected: false,
                          onTap: () => pickGround(true),
                        ),
                        _ColorChip(
                          label: l10n.lyricsGroundColorB,
                          color: Color(style.groundB),
                          icon: Icons.colorize_rounded,
                          selected: false,
                          onTap: () => pickGround(false),
                        ),
                      ],
                    ),
                    _Explain(l10n.lyricsGroundCustomHint, focus),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  Text(l10n.lyricsStyleColor.toUpperCase(), style: label),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _ColorChip(
                        label: l10n.lyricsColorTheme,
                        color: colors.onSurface,
                        selected: style.colorMode == LyricsColorMode.theme,
                        onTap: () => set(
                          style.copyWith(colorMode: LyricsColorMode.theme),
                        ),
                      ),
                      _ColorChip(
                        label: l10n.lyricsColorArtwork,
                        color: LyricsStyle.ensureContrast(
                          artwork ?? colors.primary,
                          dark: colors.brightness == Brightness.dark,
                        ),
                        icon: Icons.album_rounded,
                        selected: style.colorMode == LyricsColorMode.artwork,
                        onTap: () => set(
                          style.copyWith(colorMode: LyricsColorMode.artwork),
                        ),
                      ),
                      for (final c in LyricsStyle.swatches)
                        _Swatch(
                          color: LyricsStyle.ensureContrast(
                            Color(c),
                            dark: colors.brightness == Brightness.dark,
                          ),
                          selected:
                              style.colorMode == LyricsColorMode.custom &&
                              style.customColor == c,
                          onTap: () => set(
                            style.copyWith(
                              colorMode: LyricsColorMode.custom,
                              customColor: c,
                            ),
                          ),
                        ),
                      // Qualquer cor, no disco cromático (o contraste é
                      // ajustado depois, como nas cores da paleta).
                      _ColorChip(
                        label: l10n.lyricsColorPick,
                        color: customColorIsFree
                            ? Color(style.customColor)
                            : colors.onSurface.withValues(alpha: 0.2),
                        icon: Icons.colorize_rounded,
                        selected: customColorIsFree,
                        onTap: () async {
                          final c = await showColorWheelSheet(
                            context,
                            initial: Color(style.customColor),
                          );
                          if (c == null) return;
                          set(
                            style.copyWith(
                              colorMode: LyricsColorMode.custom,
                              customColor: c.toARGB32(),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: style.showGaps,
                    onChanged: (v) => set(style.copyWith(showGaps: v)),
                    title: Text(l10n.lyricsStyleGaps),
                    subtitle: Text(
                      l10n.lyricsStyleGapsDesc,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurface.withValues(alpha: 0.5),
                      ),
                    ),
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

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: selected
                ? accent.withValues(alpha: 0.16)
                : colors.onSurface.withValues(alpha: 0.04),
            border: Border.all(
              color: selected
                  ? accent.withValues(alpha: 0.75)
                  : Colors.transparent,
              width: 1.4,
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedScale(
                scale: selected ? 1.12 : 1,
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutBack,
                child: Icon(
                  icon,
                  size: 22,
                  color: selected
                      ? accent
                      : colors.onSurface.withValues(alpha: 0.6),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected
                      ? colors.onSurface
                      : colors.onSurface.withValues(alpha: 0.65),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ColorChip extends StatelessWidget {
  const _ColorChip({
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.fromLTRB(6, 6, 12, 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(40),
          color: colors.onSurface.withValues(alpha: 0.05),
          border: Border.all(
            color: selected ? color : colors.onSurface.withValues(alpha: 0.08),
            width: selected ? 2 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
              child: icon == null
                  ? null
                  : Icon(
                      icon,
                      size: 14,
                      color:
                          ThemeData.estimateBrightnessForColor(color) ==
                              Brightness.dark
                          ? Colors.white
                          : Colors.black87,
                    ),
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.color,
    required this.selected,
    required this.onTap,
  });
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        width: 34,
        height: 34,
        padding: EdgeInsets.all(selected ? 3 : 0),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? color : colors.onSurface.withValues(alpha: 0.1),
            width: 2,
          ),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(shape: BoxShape.circle, color: color),
        ),
      ),
    );
  }
}

/// Letra de demonstração a "tocar" com o estilo atual: a linha avança a cada
/// 2,6 s, com progresso e pulso simulados.
class _LivePreview extends StatefulWidget {
  const _LivePreview({
    required this.style,
    required this.focus,
    required this.backdrop,
    this.ground,
  });
  final LyricsStyle style;
  final Color focus;
  final BackdropColors backdrop;

  /// Cores do chão em gradiente; null = chão clássico (segue o tema).
  final List<Color>? ground;

  @override
  State<_LivePreview> createState() => _LivePreviewState();
}

class _LivePreviewState extends State<_LivePreview>
    with SingleTickerProviderStateMixin {
  static const _lineMs = 2600;
  late final Ticker _ticker;
  final ValueNotifier<Duration> _clock = ValueNotifier(Duration.zero);
  int _cur = 0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((e) {
      _clock.value = e;
      final idx = (e.inMilliseconds ~/ _lineMs) % 4;
      if (idx != _cur) setState(() => _cur = idx);
    })..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final lines = [
      l10n.lyricsStylePreview1,
      l10n.lyricsStylePreview2,
      l10n.lyricsStylePreview3,
      l10n.lyricsStylePreview4,
    ];
    return Container(
      height: 220,
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: colors.onSurface.withValues(alpha: 0.06)),
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        // Opaco: nada da lista aparece por trás da pré-visualização.
        color: colors.surface,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors:
              widget.ground ??
              [
                Color.alphaBlend(
                  widget.focus.withValues(alpha: 0.10),
                  colors.surface,
                ),
                colors.surface,
              ],
        ),
        border: Border.all(color: colors.onSurface.withValues(alpha: 0.06)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(
            child: LyricsBackdropView(
              kind: widget.style.backdrop,
              colors: widget.backdrop,
              position: _clock,
              energyOf: (p) => math
                  .pow(
                    (0.5 + 0.5 * math.sin(p.inMilliseconds / 470 * math.pi))
                        .toDouble(),
                    3,
                  )
                  .toDouble(),
            ),
          ),
          ShaderMask(
            // Esmaece topo e base — a "janela" sugere uma letra maior por trás.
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
              stops: [0, 0.18, 0.82, 1],
            ).createShader(r),
            child: AnimatedSlide(
              // A janela desliza para manter a linha cantada ao centro.
              offset: Offset(0, -(_cur - 1.2) * 0.2),
              duration: const Duration(milliseconds: 600),
              curve: Curves.easeOutCubic,
              // A letra é maior do que a janela (é cortada de propósito);
              // sem o OverflowBox, com texto ampliado a coluna transbordava.
              child: OverflowBox(
                alignment: Alignment.topCenter,
                minHeight: 0,
                maxHeight: double.infinity,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 26,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < lines.length; i++)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: LyricLineFx(
                            text: lines[i],
                            offset: i - _cur,
                            style: widget.style,
                            baseColor: widget.ground == null
                                ? colors.onSurface
                                : Colors.white,
                            focusColor: widget.focus,
                            fontSize: 19,
                            clock: i == _cur ? _clock : null,
                            progressOf: (p) =>
                                ((p.inMilliseconds % _lineMs) /
                                        (_lineMs * 0.85))
                                    .clamp(0.0, 1.0),
                            pulseOf: (p) => math
                                .pow(
                                  (0.5 +
                                          0.5 *
                                              math.sin(
                                                p.inMilliseconds /
                                                    470 *
                                                    math.pi,
                                              ))
                                      .toDouble(),
                                  3,
                                )
                                .toDouble(),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
