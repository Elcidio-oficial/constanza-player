part of '../settings_page.dart';

String controlStyleName(AppLocalizations l10n, ControlStyle s) => switch (s) {
  ControlStyle.classic => l10n.controlStyleClassic,
  ControlStyle.outline => l10n.controlStyleOutline,
  ControlStyle.solid => l10n.controlStyleSolid,
  ControlStyle.squircle => l10n.controlStyleSquircle,
  ControlStyle.capsule => l10n.controlStyleCapsule,
  ControlStyle.vinyl => l10n.controlStyleVinyl,
  ControlStyle.hifi => l10n.controlStyleHifi,
  ControlStyle.ring => l10n.controlStyleRing,
  ControlStyle.pixel => l10n.controlStylePixel,
  ControlStyle.sketch => l10n.controlStyleSketch,
  ControlStyle.glyph => l10n.controlStyleGlyph,
};

/// Escolha do estilo dos botões: cada opção mostra os três botões reais.
class _ControlStyleSheet extends ConsumerWidget {
  const _ControlStyleSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final current = ref.watch(controlStyleProvider);
    final cc = ControlColors.of(colors.primary, colors.onSurface);

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.md,
            AppSpacing.lg,
          ),
          children: [
            Text(
              l10n.controlStyleTitle,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.controlStyleDesc,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurface.withValues(alpha: 0.65),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: AppSpacing.sm,
              crossAxisSpacing: AppSpacing.sm,
              childAspectRatio: 1.35,
              children: [
                for (final s in ControlStyle.values)
                  _StyleOption(
                    style: s,
                    name: controlStyleName(l10n, s),
                    selected: s == current,
                    colors: cc,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      ref.read(controlStyleProvider.notifier).set(s);
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StyleOption extends StatelessWidget {
  const _StyleOption({
    required this.style,
    required this.name,
    required this.selected,
    required this.colors,
    required this.onTap,
  });
  final ControlStyle style;
  final String name;
  final bool selected;
  final ControlColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget paint(ControlGlyph g, double size) => CustomPaint(
      size: Size.square(size),
      painter: ControlPainter(style: style, glyph: g, colors: colors),
    );
    return Material(
      color: scheme.onSurface.withValues(alpha: selected ? 0.08 : 0.035),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        side: BorderSide(
          color: selected ? scheme.primary : Colors.transparent,
          width: 2,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Column(
            children: [
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    paint(ControlGlyph.previous, 30),
                    const SizedBox(width: 6),
                    paint(ControlGlyph.play, 46),
                    const SizedBox(width: 6),
                    paint(ControlGlyph.next, 30),
                  ],
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                  if (selected)
                    Icon(Icons.check_rounded, size: 18, color: scheme.primary),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
