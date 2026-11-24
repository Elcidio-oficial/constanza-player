import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:constanza_player/l10n/gen/app_localizations.dart';
import 'package:constanza_player/presentation/providers/floating_lyrics_provider.dart';

/// Interruptor da letra flutuante (menu da letra). A transparência não se
/// regula: o cartão fica transparente sozinho após 60 s sem toques.
class FloatingLyricsTile extends ConsumerWidget {
  const FloatingLyricsTile({super.key});

  Future<void> _toggle(BuildContext context, WidgetRef ref, bool on) async {
    final c = ref.read(floatingLyricsProvider.notifier);
    if (!on) {
      await c.setEnabled(false);
      return;
    }
    // Explica antes de mandar a pessoa para as Definições do sistema.
    final l10n = AppLocalizations.of(context);
    final ok = await c.setEnabled(true);
    if (ok || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.picture_in_picture_alt_rounded),
        title: Text(l10n.floatingLyricsPermissionTitle),
        content: Text(l10n.floatingLyricsPermissionBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l10n.commonOk),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final s = ref.watch(floatingLyricsProvider);
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.55);
    return SwitchListTile.adaptive(
      secondary: const Icon(Icons.picture_in_picture_alt_rounded),
      value: s.enabled,
      onChanged: (v) => _toggle(context, ref, v),
      title: Text(l10n.floatingLyricsTitle),
      subtitle: Text(
        s.blocked && s.enabled
            ? l10n.floatingLyricsBlocked
            : l10n.floatingLyricsDesc,
        style: theme.textTheme.bodySmall?.copyWith(
          color: s.blocked && s.enabled ? theme.colorScheme.error : muted,
        ),
      ),
    );
  }
}
