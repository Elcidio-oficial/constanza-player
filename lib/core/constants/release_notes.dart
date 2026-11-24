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
  version: '1.9.2',
  date: DateTime(2026, 11, 24),
  highlights: const [
    ReleaseNoteItem(
      icon: Icons.picture_in_picture_alt_rounded,
      titlePt: 'Letra flutuante à sua medida',
      bodyPt:
          'Redimensione pelo canto na largura e na altura, e ajuste a letra '
          'com A−/A+. Após 60 segundos sem toques fica transparente.',
      titleEn: 'Floating lyrics your way',
      bodyEn:
          'Resize from the corner in width and height, and change the text '
          'size with A−/A+. After 60 seconds without touches it turns '
          'transparent.',
    ),
    ReleaseNoteItem(
      icon: Icons.unfold_less_rounded,
      titlePt: 'Recolher os controlos na letra',
      bodyPt:
          'Toque na pega ou deslize para baixo para a letra ocupar o ecrã '
          'todo; deslize para cima para voltar aos controlos.',
      titleEn: 'Collapse controls on lyrics',
      bodyEn:
          'Tap the handle or swipe down so lyrics fill the screen; swipe up '
          'to bring the controls back.',
    ),
  ],
  fixesPt: const [
    'Os tutoriais guiados podem ser saltados a qualquer momento.',
    'O menu da letra segue o tema da app (claro no modo Claro).',
  ],
  fixesEn: const [
    'Guided tutorials can be skipped at any time.',
    'The lyrics menu follows the app theme (light in Light mode).',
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
