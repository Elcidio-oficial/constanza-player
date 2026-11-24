import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:constanza_player/core/theme/app_spacing.dart';
import 'package:constanza_player/core/theme/color_scheme_x.dart';
import 'package:constanza_player/l10n/gen/app_localizations.dart';
import 'package:constanza_player/presentation/widgets/tutorial/tutorial.dart';

/// Lista de tutoriais guiados: estado (visto ou não) e rever cada um.
///
/// "Rever" abre o módulo (quando tem ecrã próprio) e mostra o tutorial lá,
/// para os destaques apontarem para os elementos reais.
class TutorialsPage extends StatefulWidget {
  const TutorialsPage({super.key});

  @override
  State<TutorialsPage> createState() => _TutorialsPageState();
}

class _TutorialsPageState extends State<TutorialsPage> {
  /// Rota de cada módulo; null = mostra os cartões aqui mesmo.
  static const _routes = {
    TutorialModule.firstRun: '/home',
    TutorialModule.home: '/home',
    TutorialModule.songs: '/songs',
    TutorialModule.playlists: '/playlists',
    TutorialModule.search: '/search',
    TutorialModule.nowPlaying: '/now-playing',
    TutorialModule.equalizer: '/equalizer',
    TutorialModule.moments: '/moments',
    TutorialModule.recap: '/recap',
    TutorialModule.settings: '/settings',
  };

  Future<void> _replay(TutorialModule m) async {
    final route = _routes[m];
    if (route == null) {
      await showTutorial(context, m);
      if (mounted) setState(() {});
      return;
    }
    // Abre o módulo; o gatilho dele mostra o tutorial (já não está "visto").
    // Ecrãs novos mostram-no ao montar; abas já montadas ouvem o pedido.
    await TutorialProgress.unmark(m);
    if (!mounted) return;
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    if (_tabs.contains(route)) {
      router.go(route);
    } else {
      router.push(route);
    }
    TutorialProgress.requestReplay(m);
  }

  static const _tabs = {
    '/home',
    '/songs',
    '/playlists',
    '/search',
    '/settings',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.tutorialsTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.xs,
          AppSpacing.md,
          AppSpacing.xxl,
        ),
        children: [
          Text(
            l10n.tutorialsIntro,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.fadedText(0.6),
              height: 1.4,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          for (final m in TutorialModule.values) _tile(context, m),
          const SizedBox(height: AppSpacing.md),
          OutlinedButton.icon(
            onPressed: () async {
              await TutorialProgress.resetAll();
              if (!context.mounted) return;
              setState(() {});
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text(l10n.tutorialsResetDone)));
            },
            icon: const Icon(Icons.restart_alt_rounded),
            label: Text(l10n.tutorialsResetAll),
          ),
        ],
      ),
    );
  }

  Widget _tile(BuildContext context, TutorialModule m) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final info = tutorialModuleInfo(context, m);
    final seen = TutorialProgress.isSeen(m);

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Material(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          onTap: () => _replay(m),
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(info.icon, color: colors.primary, size: 22),
          ),
          title: Text(
            info.title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Text(info.subtitle),
          trailing: seen
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.check_circle_rounded,
                      size: 18,
                      color: colors.primary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      l10n.tutorialsSeen,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.primary,
                      ),
                    ),
                  ],
                )
              : TextButton(
                  onPressed: () => _replay(m),
                  child: Text(l10n.tutorialsReplay),
                ),
        ),
      ),
    );
  }
}
