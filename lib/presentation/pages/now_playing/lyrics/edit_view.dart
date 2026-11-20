// ignore_for_file: deprecated_member_use, curly_braces_in_flow_control_structures, unused_element_parameter
part of '../now_playing_page.dart';

// ── Edições pendentes ──────────────────────────────────────────
// Cada tecla NÃO vai para o provider: isso reconstruía a página inteira
// (fundo animado, capa desfocada, todas as caixas) e travava a escrita.
// O texto fica aqui e é aplicado de uma vez numa pausa, ao guardar, ao
// reordenar ou ao apagar uma linha.

final Map<int, String> _pendingLyricEdits = {};
Timer? _pendingLyricTimer;

/// Aplica no provider o que foi escrito e ainda não foi gravado.
void _flushLyricEdits(LyricsNotifier n) {
  _pendingLyricTimer?.cancel();
  _pendingLyricTimer = null;
  if (_pendingLyricEdits.isEmpty) return;
  final edits = Map.of(_pendingLyricEdits);
  _pendingLyricEdits.clear();
  edits.forEach((i, text) => n.updateLine(i, text: text));
}

class _EditView extends ConsumerStatefulWidget {
  const _EditView({required this.song});
  final Song song;

  @override
  ConsumerState<_EditView> createState() => _EditViewState();
}

class _EditViewState extends ConsumerState<_EditView> {
  late final LyricsNotifier _notifier = ref.read(lyricsProvider.notifier);

  @override
  void dispose() {
    // Sair do editor (voltar, trocar de faixa) não perde o que foi escrito.
    _flushLyricEdits(_notifier);
    super.dispose();
  }

  void _queueEdit(int i, String text) {
    _pendingLyricEdits[i] = text;
    _pendingLyricTimer?.cancel();
    _pendingLyricTimer = Timer(
      const Duration(milliseconds: 600),
      () => _flushLyricEdits(_notifier),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final lines = ref.watch(lyricsProvider.select((s) => s.lines));
    final n = ref.read(lyricsProvider.notifier);
    final l10n = AppLocalizations.of(context);

    if (lines.isEmpty) {
      return Center(
        child: Text(
          l10n.lyricsEditEmptyHint,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.fadedText(0.4),
          ),
          textAlign: TextAlign.center,
        ),
      );
    }

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.xs,
          ),
          color: colors.primary.withValues(alpha: 0.04),
          child: Row(
            children: [
              Icon(
                Icons.info_outline_rounded,
                size: 14,
                color: colors.fadedText(0.3),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  l10n.lyricsEditTip,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.fadedText(0.35),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ReorderableListView.builder(
            padding: const EdgeInsets.only(bottom: 80),
            itemCount: lines.length,
            onReorder: (a, b) {
              _flushLyricEdits(n);
              n.reorderLines(a, b);
            },
            itemBuilder: (_, i) {
              final line = lines[i];
              return _EditLineItem(
                // Chave pela posição — NUNCA pelo texto: com o texto na chave, cada
                // tecla recriava a caixa e o foco saltava para outra.
                key: ValueKey('line_$i'),
                line: line,
                index: i,
                colors: colors,
                theme: theme,
                onEditText: (text) => _queueEdit(i, text),
                onDelete: () {
                  _flushLyricEdits(n);
                  n.removeLine(i);
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _EditLineItem extends StatefulWidget {
  const _EditLineItem({
    super.key,
    required this.line,
    required this.index,
    required this.colors,
    required this.theme,
    required this.onEditText,
    required this.onDelete,
  });
  final LyricLine line;
  final int index;
  final ColorScheme colors;
  final ThemeData theme;
  final ValueChanged<String> onEditText;
  final VoidCallback onDelete;

  @override
  State<_EditLineItem> createState() => _EditLineItemState();
}

class _EditLineItemState extends State<_EditLineItem> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.line.text);
  }

  @override
  void didUpdateWidget(_EditLineItem old) {
    super.didUpdateWidget(old);
    if (old.line.text != widget.line.text && _ctrl.text != widget.line.text)
      _ctrl.text = widget.line.text;
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final t = widget.theme;
    return Container(
      margin: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: c.surfaceContainer,
        borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
      ),
      child: Row(
        children: [
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: TextField(
              controller: _ctrl,
              onChanged: widget.onEditText,
              style: t.textTheme.bodyMedium,
              decoration: const InputDecoration(
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.symmetric(vertical: 12),
              ),
              maxLines: null,
              textCapitalization: TextCapitalization.sentences,
            ),
          ),
          IconButton(
            icon: Icon(
              Icons.remove_circle_outline,
              size: 18,
              color: c.fadedText(0.3),
            ),
            onPressed: widget.onDelete,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Icon(
              Icons.drag_handle_rounded,
              size: 18,
              color: c.onSurface.withValues(alpha: 0.2),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// EMPTY STATE
// ============================================================
