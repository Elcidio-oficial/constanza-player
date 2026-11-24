import 'package:material_ui/material_ui.dart';
import 'package:constanza_player/core/constants/release_notes.dart';
import 'package:constanza_player/core/theme/app_spacing.dart';
import 'package:constanza_player/core/theme/color_scheme_x.dart';
import 'package:constanza_player/l10n/gen/app_localizations.dart';

/// Ecrã "O que há de novo": aparece uma vez depois de uma atualização (ver
/// [shouldShowWhatsNew]) e fica acessível em Configurações → Sobre.
///
/// Tipográfico e sóbrio, como as notas de uma edição: o número da versão em
/// destaque, as novidades numeradas e separadas por filetes, e as correções
/// numa lista simples. Sem cartões, ícones nem animações em cascata.
class WhatsNewPage extends StatelessWidget {
  const WhatsNewPage({super.key, required this.notes});

  final ReleaseNotes notes;

  /// Abre como página inteira por cima de tudo (navegador raiz).
  static Future<void> open(BuildContext context, ReleaseNotes notes) {
    return Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder(
        pageBuilder: (_, __, ___) => WhatsNewPage(notes: notes),
        transitionsBuilder: (_, animation, __, child) => FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: child,
        ),
        transitionDuration: const Duration(milliseconds: 300),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context);
    final fixes = notes.fixes(locale);
    final date = MaterialLocalizations.of(context).formatMediumDate(notes.date);
    final rule = Divider(
      height: 1,
      thickness: 1,
      color: colors.onSurface.withValues(alpha: 0.08),
    );

    return Scaffold(
      backgroundColor: colors.surface,
      body: SafeArea(
        child: Center(
          // Na janela larga do Windows a coluna não estica até às bordas.
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.xxl,
                      AppSpacing.lg,
                      AppSpacing.lg,
                    ),
                    children: [
                      // ── Cabeçalho: versão em destaque ──────────────
                      Text(
                        l10n.aboutWhatsNew,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.fadedText(0.55),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        notes.version,
                        style: theme.textTheme.displayMedium?.copyWith(
                          fontWeight: FontWeight.w300,
                          letterSpacing: -1.5,
                          height: 1,
                          color: colors.onSurface,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        date,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.fadedText(0.45),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xl),

                      // ── Novidades numeradas ────────────────────────
                      rule,
                      for (final (i, item) in notes.highlights.indexed) ...[
                        _Highlight(index: i + 1, item: item, locale: locale),
                        rule,
                      ],

                      // ── Correções ──────────────────────────────────
                      if (fixes.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.xl),
                        Text(
                          l10n.whatsNewFixesTitle,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        for (final fix in fixes)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '–',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: colors.fadedText(0.35),
                                    height: 1.45,
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Text(
                                    fix,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: colors.fadedText(0.7),
                                      height: 1.45,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.sm,
                    AppSpacing.lg,
                    AppSpacing.lg,
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.onSurface,
                        foregroundColor: colors.surface,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(
                        l10n.whatsNewContinue,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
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

/// Uma novidade: número discreto à esquerda, título e descrição.
class _Highlight extends StatelessWidget {
  const _Highlight({
    required this.index,
    required this.item,
    required this.locale,
  });

  final int index;
  final ReleaseNoteItem item;
  final Locale locale;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.md + 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 36,
            child: Text(
              index.toString().padLeft(2, '0'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.fadedText(0.35),
                fontWeight: FontWeight.w500,
                height: 1.6,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title(locale),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  item.body(locale),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.fadedText(0.65),
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
