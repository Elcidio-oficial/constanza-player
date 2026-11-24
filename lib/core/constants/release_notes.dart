import 'package:material_ui/material_ui.dart';

/// Uma novidade mostrada no ecrã "O que há de novo".
class ReleaseNoteItem {
  const ReleaseNoteItem({
    required this.icon,
    required this.titlePt,
    required this.bodyPt,
    required this.titleEn,
    required this.bodyEn,
  });

  final IconData icon;
  final String titlePt;
  final String bodyPt;
  final String titleEn;
  final String bodyEn;

  String title(Locale locale) =>
      locale.languageCode == 'pt' ? titlePt : titleEn;
  String body(Locale locale) => locale.languageCode == 'pt' ? bodyPt : bodyEn;
}

class ReleaseNotes {
  const ReleaseNotes({
    required this.version,
    required this.date,
    required this.highlights,
    this.fixesPt = const [],
    this.fixesEn = const [],
  });

  final String version;
  final DateTime date;
  final List<ReleaseNoteItem> highlights;
  final List<String> fixesPt;
  final List<String> fixesEn;

  List<String> fixes(Locale locale) =>
      locale.languageCode == 'pt' ? fixesPt : fixesEn;
}

/// Notas da versão atual, escritas para quem usa o app (não para quem o
/// programa). Ao mudar a versão no pubspec, atualize [currentReleaseNotes];
/// `test/release_notes_test.dart` falha se ficarem desalinhadas.
final currentReleaseNotes = ReleaseNotes(
  version: '1.9.0',
  date: DateTime(2026, 11, 24),
  highlights: const [
    ReleaseNoteItem(
      icon: Icons.picture_in_picture_alt_rounded,
      titlePt: 'Letra flutuante',
      bodyPt:
          'A letra fica por cima das outras apps quando sai da Constanza. '
          'Arraste para mover, minimize numa bolha e ajuste a transparência.',
      titleEn: 'Floating lyrics',
      bodyEn:
          'Lyrics stay on top of other apps when you leave Constanza. Drag to '
          'move, minimise to a bubble and adjust the transparency.',
    ),
    ReleaseNoteItem(
      icon: Icons.translate_rounded,
      titlePt: 'Traduza as letras',
      bodyPt:
          'Escreva a tradução linha a linha e veja-a por baixo do original. '
          'O refrão traduz-se uma vez e a tradução vai no seu backup.',
      titleEn: 'Translate lyrics',
      bodyEn:
          'Write the translation line by line and see it under the original. '
          'Translate the chorus once; it goes into your backup.',
    ),
    ReleaseNoteItem(
      icon: Icons.palette_rounded,
      titlePt: 'Fundos da letra em gradiente',
      bodyPt:
          '16 gradientes, a capa com as cores dela por cima, ou o seu próprio '
          'gradiente e cor da letra escolhidos num disco cromático.',
      titleEn: 'Gradient lyrics backgrounds',
      bodyEn:
          '16 gradients, the cover tinted with its own colours, or your own '
          'gradient and lyrics colour picked on a colour wheel.',
    ),
    ReleaseNoteItem(
      icon: Icons.bedtime_rounded,
      titlePt: 'Ecrã de repouso seguro no bolso',
      bodyPt:
          'Os ecrãs de repouso mostram só a linha do tempo: já não pausam nem '
          'saltam músicas com toques sem querer.',
      titleEn: 'Pocket-safe idle screen',
      bodyEn:
          'Idle screens now show only the timeline: no more accidental pauses '
          'or skips from stray touches.',
    ),
  ],
  fixesPt: const [
    'Novo estilo de controlos "Só ícones".',
    'Cores do Now Playing mais fiéis à capa: capas escuras já não dão '
        'fundos castanhos.',
    'Texto do Now Playing sempre legível sobre capas claras.',
  ],
  fixesEn: const [
    'New "Icons only" control style.',
    'Now Playing colours truer to the cover: dark covers no longer give '
        'brown backgrounds.',
    'Now Playing text always readable on light covers.',
  ],
);

/// Compara versões "1.7.0" numericamente: >0 se [a] > [b].
int compareVersions(String a, String b) {
  final pa = a.split('.').map((s) => int.tryParse(s) ?? 0).toList();
  final pb = b.split('.').map((s) => int.tryParse(s) ?? 0).toList();
  for (var i = 0; i < 3; i++) {
    final d = (i < pa.length ? pa[i] : 0) - (i < pb.length ? pb[i] : 0);
    if (d != 0) return d;
  }
  return 0;
}

/// Mostrar "O que há de novo"? Só depois de uma atualização: nunca numa
/// instalação nova (já há o onboarding), nem duas vezes para a mesma versão.
bool shouldShowWhatsNew({
  required String current,
  required String? lastSeen,
  required bool hadDataAtLaunch,
}) {
  if (lastSeen == null) return hadDataAtLaunch;
  return compareVersions(current, lastSeen) > 0;
}
