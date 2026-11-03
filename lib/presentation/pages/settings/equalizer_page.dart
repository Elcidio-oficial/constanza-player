import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:constanza_player/core/theme/color_scheme_x.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:constanza_player/l10n/gen/app_localizations.dart';
import 'package:constanza_player/core/theme/app_spacing.dart';
import 'package:constanza_player/presentation/providers/audio_settings_provider.dart';
import 'package:constanza_player/presentation/providers/artwork_provider.dart';
import 'package:constanza_player/presentation/providers/theme_provider.dart';
import 'package:constanza_player/presentation/widgets/background_wrapper.dart';
import 'package:constanza_player/core/utils/background_helper.dart';
import 'package:constanza_player/services/audio_effects_service.dart';
import 'package:go_router/go_router.dart';

/// Equalizador — EQ gráfico de 10 bandas com curva de resposta,
/// pré-amplificador, presets, som espacial (3D/8D) e efeitos.
class EqualizerPage extends ConsumerWidget {
  const EqualizerPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final s = ref.watch(audioSettingsProvider);
    final notifier = ref.read(audioSettingsProvider.notifier);
    final palette = ref.watch(artworkPaletteProvider);
    final accent = palette?.vibrant ?? palette?.dominant ?? colors.primary;
    final l10n = AppLocalizations.of(context);
    final themeState = ref.watch(themeProvider);
    final pro = AudioEffectsService.proEngine;

    return BackgroundWrapper(
      child: Scaffold(
        backgroundColor: BackgroundHelper.scaffoldColor(colors, themeState),
        appBar: AppBar(
          backgroundColor: BackgroundHelper.appBarColor(colors, themeState),
          title: Text(
            l10n.eqTitle,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w300,
            ),
          ),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () => context.pop(),
          ),
          actions: [
            IconButton(
              tooltip: l10n.eqReset,
              icon: const Icon(Icons.restart_alt_rounded),
              onPressed: s.eqEnabled ? notifier.resetEq : null,
            ),
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.xs),
              child: Switch.adaptive(
                value: s.eqEnabled,
                onChanged: (_) => notifier.toggleEq(),
              ),
            ),
          ],
        ),
        body: AnimatedOpacity(
          opacity: s.eqEnabled ? 1.0 : 0.35,
          duration: const Duration(milliseconds: 200),
          child: AbsorbPointer(
            absorbing: !s.eqEnabled,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.md,
                AppSpacing.xxl,
              ),
              children: [
                // === CURVA + BANDAS ===
                _GraphicEq(
                  bands: s.eqBands,
                  accent: accent,
                  onChanged: notifier.setBand,
                ),
                const SizedBox(height: AppSpacing.md),

                // === PRÉ-AMPLIFICADOR ===
                _EffectSlider(
                  label: l10n.eqPreamp,
                  value: s.preamp,
                  min: -12,
                  max: 6,
                  divisions: 36,
                  displayValue: _db(s.preamp),
                  onChanged: notifier.setPreamp,
                  accent: accent,
                ),
                if (pro)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Row(
                      children: [
                        Icon(
                          Icons.verified_rounded,
                          size: 14,
                          color: accent.withValues(alpha: 0.8),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            l10n.eqLimiterOn,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.fadedText(0.5),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                const SizedBox(height: AppSpacing.xl),

                // === PRESETS ===
                _SectionLabel(l10n.eqPresets),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    for (final p in kEqPresets.where((p) => p.id != 'custom'))
                      ChoiceChip(
                        label: Text(p.name),
                        selected: s.eqPresetId == p.id,
                        selectedColor: accent,
                        labelStyle: TextStyle(
                          color: s.eqPresetId == p.id
                              ? Colors.white
                              : colors.fadedText(0.7),
                          fontWeight: s.eqPresetId == p.id
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                        showCheckmark: false,
                        onSelected: (_) => notifier.setPreset(p.id),
                      ),
                    if (s.eqPresetId == 'custom')
                      ChoiceChip(
                        label: Text(l10n.eqCustom),
                        selected: true,
                        selectedColor: accent,
                        showCheckmark: false,
                        labelStyle: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                        onSelected: (_) {},
                      ),
                  ],
                ),

                const SizedBox(height: AppSpacing.xl),

                // === SOM ESPACIAL ===
                _SectionLabel(l10n.eqSpatial),
                const SizedBox(height: AppSpacing.sm),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<SpatialMode>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(
                        value: SpatialMode.off,
                        label: Text(l10n.eqOff),
                      ),
                      const ButtonSegment(
                        value: SpatialMode.threeD,
                        label: Text('3D'),
                        icon: Icon(Icons.surround_sound_rounded),
                      ),
                      ButtonSegment(
                        value: SpatialMode.eightD,
                        label: const Text('8D'),
                        icon: const Icon(Icons.threesixty_rounded),
                      ),
                    ],
                    selected: {s.spatial},
                    onSelectionChanged: (v) {
                      HapticFeedback.selectionClick();
                      notifier.setSpatial(v.first);
                    },
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  switch (s.spatial) {
                    SpatialMode.off => l10n.eqSpatialOffDesc,
                    SpatialMode.threeD => l10n.eqSpatial3dDesc,
                    SpatialMode.eightD => l10n.eqSpatial8dDesc,
                  },
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.fadedText(0.55),
                  ),
                ),
                if (s.spatial != SpatialMode.off) ...[
                  const SizedBox(height: AppSpacing.md),
                  _EffectSlider(
                    label: l10n.eqSpatialIntensity,
                    value: s.spatialIntensity,
                    max: 10,
                    displayValue: '${s.spatialIntensity.round()}',
                    onChanged: notifier.setSpatialIntensity,
                    accent: accent,
                  ),
                ],
                if (s.spatial == SpatialMode.eightD) ...[
                  const SizedBox(height: AppSpacing.sm),
                  _EffectSlider(
                    label: l10n.eqRotation,
                    value: s.rotationSeconds,
                    min: 3,
                    max: 20,
                    divisions: 17,
                    displayValue: l10n.eqRotationValue(s.rotationSeconds.round()),
                    onChanged: notifier.setRotationSeconds,
                    accent: accent,
                  ),
                ],

                const SizedBox(height: AppSpacing.xl),

                // === EFEITOS ===
                _SectionLabel(l10n.eqEffects),
                const SizedBox(height: AppSpacing.sm),
                _EffectSlider(
                  label: l10n.eqBassBoost,
                  value: s.bassBoost,
                  max: 10,
                  displayValue: s.bassBoost == 0
                      ? l10n.eqOff
                      : s.bassBoost.round().toString(),
                  onChanged: notifier.setBassBoost,
                  accent: accent,
                ),
                // Com 3D/8D o Virtualizer é controlado pelo modo espacial.
                if (s.spatial == SpatialMode.off) ...[
                  const SizedBox(height: AppSpacing.sm),
                  _EffectSlider(
                    label: l10n.eqVirtualizer,
                    value: s.virtualizer,
                    max: 10,
                    displayValue: s.virtualizer == 0
                        ? l10n.eqOff
                        : s.virtualizer.round().toString(),
                    onChanged: notifier.setVirtualizer,
                    accent: accent,
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                Text(
                  l10n.eqHeadphonesHint,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.fadedText(0.4),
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

String _db(double v) {
  final s = v.abs() < 0.05 ? '0' : v.toStringAsFixed(1);
  return '${v > 0.05 ? '+' : ''}$s dB';
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.fadedText(0.4),
        letterSpacing: 1.5,
      ),
    );
  }
}

/// EQ gráfico: curva de resposta suave atrás de 10 faders verticais, com o
/// valor de cada banda por cima e a frequência por baixo.
class _GraphicEq extends StatelessWidget {
  const _GraphicEq({
    required this.bands,
    required this.accent,
    required this.onChanged,
  });
  final List<double> bands;
  final Color accent;
  final void Function(int, double) onChanged;

  static const _range = 12.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final small = theme.textTheme.labelSmall?.copyWith(
      fontSize: 9,
      color: colors.fadedText(0.45),
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return Container(
      height: 300,
      padding: const EdgeInsets.fromLTRB(4, AppSpacing.sm, 4, AppSpacing.sm),
      decoration: BoxDecoration(
        color: colors.onSurface.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: colors.outline.withValues(alpha: 0.08)),
      ),
      child: Column(
        children: [
          // Valor de cada banda.
          Row(
            children: [
              const SizedBox(width: 24),
              for (final b in bands)
                Expanded(
                  child: Text(
                    b.abs() < 0.05
                        ? '0'
                        : '${b > 0 ? '+' : ''}${b.toStringAsFixed(b.abs() < 10 ? 1 : 0)}',
                    textAlign: TextAlign.center,
                    style: small?.copyWith(
                      color: b.abs() < 0.05
                          ? colors.fadedText(0.35)
                          : accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Expanded(
            child: Row(
              children: [
                // Escala dB
                SizedBox(
                  width: 24,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('+12', style: small),
                      Text('+6', style: small),
                      Text('0', style: small),
                      Text('-6', style: small),
                      Text('-12', style: small),
                    ],
                  ),
                ),
                Expanded(
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _CurvePainter(
                            bands: bands,
                            range: _range,
                            color: accent,
                            grid: colors.onSurface.withValues(alpha: 0.07),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          for (var i = 0; i < bands.length; i++)
                            Expanded(
                              child: RotatedBox(
                                quarterTurns: 3,
                                child: SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    trackHeight: 2,
                                    thumbShape: const RoundSliderThumbShape(
                                      enabledThumbRadius: 7,
                                    ),
                                    activeTrackColor: Colors.transparent,
                                    inactiveTrackColor: colors.onSurface
                                        .withValues(alpha: 0.10),
                                    thumbColor: accent,
                                    overlayShape: const RoundSliderOverlayShape(
                                      overlayRadius: 14,
                                    ),
                                  ),
                                  child: Slider(
                                    value: bands[i].clamp(-_range, _range),
                                    min: -_range,
                                    max: _range,
                                    divisions: 48, // passos de 0,5 dB
                                    onChanged: (v) => onChanged(i, v),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              const SizedBox(width: 24),
              for (final l in kBandLabels)
                Expanded(
                  child: Text(l, textAlign: TextAlign.center, style: small),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Curva de resposta (Catmull-Rom pelos pontos das bandas) com preenchimento
/// em degradê até à linha de 0 dB.
class _CurvePainter extends CustomPainter {
  _CurvePainter({
    required this.bands,
    required this.range,
    required this.color,
    required this.grid,
  });
  final List<double> bands;
  final double range;
  final Color color;
  final Color grid;

  @override
  void paint(Canvas canvas, Size size) {
    if (bands.isEmpty) return;
    final n = bands.length;
    final colW = size.width / n;
    // O slider rodado tem o polegar a ~14 px das pontas.
    const pad = 14.0;
    final h = size.height - pad * 2;
    double y(double db) => pad + h * (1 - (db + range) / (2 * range));
    final pts = [
      for (var i = 0; i < n; i++) Offset(colW * (i + 0.5), y(bands[i])),
    ];

    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final db in [-12.0, -6.0, 0.0, 6.0, 12.0]) {
      canvas.drawLine(
        Offset(0, y(db)),
        Offset(size.width, y(db)),
        gridPaint..strokeWidth = db == 0 ? 1.4 : 1,
      );
    }

    final path = Path()..moveTo(0, pts.first.dy);
    path.lineTo(pts.first.dx, pts.first.dy);
    for (var i = 0; i < n - 1; i++) {
      final p0 = pts[math.max(i - 1, 0)];
      final p1 = pts[i];
      final p2 = pts[i + 1];
      final p3 = pts[math.min(i + 2, n - 1)];
      final c1 = p1 + (p2 - p0) / 6;
      final c2 = p2 - (p3 - p1) / 6;
      path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
    }
    path.lineTo(size.width, pts.last.dy);

    final zero = y(0);
    final fill = Path.from(path)
      ..lineTo(size.width, zero)
      ..lineTo(0, zero)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: 0.28),
            color.withValues(alpha: 0.04),
            color.withValues(alpha: 0.28),
          ],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_CurvePainter old) =>
      old.bands != bands || old.color != color || old.grid != grid;
}

/// Slider horizontal com rótulo e valor.
class _EffectSlider extends StatelessWidget {
  const _EffectSlider({
    required this.label,
    required this.value,
    required this.max,
    required this.displayValue,
    required this.onChanged,
    required this.accent,
    this.min = 0,
    this.divisions,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final String displayValue;
  final ValueChanged<double> onChanged;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurface.withValues(alpha: 0.75),
              ),
            ),
            Text(
              displayValue,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.fadedText(0.5),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: accent,
            inactiveTrackColor: accent.withValues(alpha: 0.15),
            thumbColor: accent,
            trackHeight: 2.5,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}
