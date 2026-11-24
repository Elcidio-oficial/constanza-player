import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:constanza_player/core/theme/app_spacing.dart';
import 'package:constanza_player/l10n/gen/app_localizations.dart';
import 'package:constanza_player/services/lyrics_translation_service.dart';

/// Abre o editor de tradução. Devolve `true` se algo foi guardado/apagado.
Future<bool> openTranslationEditor(
  BuildContext context, {
  required String songId,
  required String title,
  required String artist,
  required List<String> original,
}) async {
  final changed = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => TranslationEditorPage(
        songId: songId,
        title: title,
        artist: artist,
        original: original,
      ),
    ),
  );
  return changed ?? false;
}

/// Editor de tradução de uma letra, linha a linha.
///
/// Cada linha única aparece uma vez (um refrão traduz-se uma vez e vale
/// para todas as repetições — ver [LyricsTranslationService.align]).
class TranslationEditorPage extends StatefulWidget {
  const TranslationEditorPage({
    super.key,
    required this.songId,
    required this.title,
    required this.artist,
    required this.original,
  });

  final String songId;
  final String title;
  final String artist;
  final List<String> original;

  /// Linhas únicas (pelo texto normalizado), pela ordem em que aparecem.
  @visibleForTesting
  static List<String> uniqueLines(List<String> original) {
    final seen = <String>{};
    return [
      for (final o in original)
        if (o.trim().isNotEmpty &&
            seen.add(LyricsTranslationService.normalize(o)))
          o.trim(),
    ];
  }

  /// Idiomas sugeridos, pelo nome no próprio idioma (não precisam de
  /// tradução da interface).
  static const languages = <(String, String)>[
    ('pt', 'Português'),
    ('en', 'English'),
    ('es', 'Español'),
    ('fr', 'Français'),
    ('de', 'Deutsch'),
    ('it', 'Italiano'),
    ('ja', '日本語'),
    ('ko', '한국어'),
  ];

  @override
  State<TranslationEditorPage> createState() => _TranslationEditorPageState();
}

class _TranslationEditorPageState extends State<TranslationEditorPage> {
  late final List<String> _lines = TranslationEditorPage.uniqueLines(
    widget.original,
  );
  late final List<TextEditingController> _ctrls;
  late String _lang;
  late final String _initialLang;
  late final List<String> _initialTexts;
  bool _exists = false;

  @override
  void initState() {
    super.initState();
    final saved = LyricsTranslationService.load(widget.songId);
    _exists = saved != null;
    final aligned =
        saved?.alignTo(_lines) ?? List<String?>.filled(_lines.length, null);
    _ctrls = [
      for (final t in aligned)
        TextEditingController(text: t ?? '')..addListener(_onEdit),
    ];
    _lang = saved?.lang ?? _defaultLang();
    _initialLang = _lang;
    _initialTexts = [for (final c in _ctrls) c.text];
  }

  /// O idioma da app é o palpite mais provável para a tradução.
  String _defaultLang() {
    final code = WidgetsBinding.instance.platformDispatcher.locale.languageCode;
    return TranslationEditorPage.languages.any((l) => l.$1 == code)
        ? code
        : 'pt';
  }

  void _onEdit() => setState(() {});

  @override
  void dispose() {
    for (final c in _ctrls) {
      c.dispose();
    }
    super.dispose();
  }

  int get _done => _ctrls.where((c) => c.text.trim().isNotEmpty).length;

  bool get _dirty =>
      _lang != _initialLang ||
      [
        for (var i = 0; i < _ctrls.length; i++)
          _ctrls[i].text != _initialTexts[i],
      ].any((d) => d);

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    await LyricsTranslationService.save(
      widget.songId,
      LyricsTranslation(
        lang: _lang,
        lines: [
          for (var i = 0; i < _lines.length; i++)
            TranslatedLine(_lines[i], _ctrls[i].text.trim()),
        ],
      ),
    );
    if (!mounted) return;
    HapticFeedback.lightImpact();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(l10n.lyricsTranslationSaved)));
    Navigator.of(context).pop(true);
  }

  Future<void> _delete() async {
    final l10n = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(l10n.lyricsTranslationDeleteConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.commonCancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.commonDelete),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await LyricsTranslationService.delete(widget.songId);
    if (mounted) Navigator.of(context).pop(true);
  }

  Future<bool> _confirmDiscard() async {
    final l10n = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(l10n.lyricsTranslationDiscard),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.commonCancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.lyricsTranslationDiscardAction),
          ),
        ],
      ),
    );
    return ok == true;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted = colors.onSurface.withValues(alpha: 0.6);
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard() && context.mounted) {
          Navigator.of(context).pop(false);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.lyricsTranslate),
              Text(
                '${widget.title} · ${widget.artist}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(color: muted),
              ),
            ],
          ),
          actions: [
            if (_exists)
              IconButton(
                icon: Icon(Icons.delete_outline_rounded, color: colors.error),
                tooltip: l10n.commonDelete,
                onPressed: _delete,
              ),
            TextButton(
              onPressed: _done == 0 && !_exists ? null : _save,
              child: Text(l10n.commonSave),
            ),
          ],
        ),
        body: ListView.builder(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.md,
            AppSpacing.xl,
          ),
          itemCount: _lines.length + 1,
          itemBuilder: (context, i) {
            if (i == 0) return _header(l10n, theme, muted);
            final k = i - 1;
            return Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _lines[k],
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  TextField(
                    controller: _ctrls[k],
                    minLines: 1,
                    maxLines: null,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: k == _lines.length - 1
                        ? TextInputAction.done
                        : TextInputAction.next,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: l10n.lyricsTranslationHint,
                      filled: true,
                      fillColor: colors.onSurface.withValues(alpha: 0.04),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _header(AppLocalizations l10n, ThemeData theme, Color muted) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.lyricsTranslationLanguage,
            style: theme.textTheme.labelLarge?.copyWith(color: muted),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (code, name) in TranslationEditorPage.languages)
                ChoiceChip(
                  label: Text(name),
                  selected: _lang == code,
                  onSelected: (_) => setState(() => _lang = code),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          LinearProgressIndicator(
            value: _lines.isEmpty ? 0 : _done / _lines.length,
            borderRadius: BorderRadius.circular(4),
          ),
          const SizedBox(height: 6),
          Text(
            l10n.lyricsTranslationProgress(_done, _lines.length),
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
          if (_lines.length <
              widget.original.where((o) => o.trim().isNotEmpty).length)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                l10n.lyricsTranslationRepeats,
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ),
        ],
      ),
    );
  }
}
