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
  version: '1.9.5',
  date: DateTime(2026, 12, 2),
  highlights: const [
    ReleaseNoteItem(
      icon: Icons.library_music_rounded,
      titlePt: 'Suas músicas aparecem sozinhas',
      bodyPt:
          'Não é mais preciso escolher pastas: o app encontra todas as '
          'músicas do celular e deixa de fora áudios do WhatsApp, gravações '
          'e toques. Para tirar uma pasta, vá em Configurações › Pastas.',
      titleEn: 'Your music shows up on its own',
      bodyEn:
          'No need to pick folders anymore: the app finds all the music on '
          'your phone and leaves out WhatsApp audio, recordings and '
          'ringtones. To remove a folder, go to Settings › Folders.',
    ),
    ReleaseNoteItem(
      icon: Icons.translate_rounded,
      titlePt: 'Traduzir ficou mais fácil',
      bodyPt:
          'Copie a letra, traduza grátis no Google Tradutor ou no DeepL e '
          'toque em "Colar tradução": cada linha vai para o seu verso. Ao '
          'compartilhar, escolha original, tradução ou as duas na imagem.',
      titleEn: 'Easier translating',
      bodyEn:
          'Copy the lyrics, translate for free in Google Translate or DeepL '
          'and tap "Paste translation": each line goes to its verse. When '
          'sharing, pick original, translation or both in the image.',
    ),
    ReleaseNoteItem(
      icon: Icons.nightlight_round,
      titlePt: 'Tela de repouso fora do app',
      bodyPt:
          'Ao ligar a tela de repouso, o app pede as permissões para ela '
          'aparecer também quando você desliga o celular fora do app.',
      titleEn: 'Idle screen outside the app',
      bodyEn:
          'When you turn on the idle screen, the app asks for the permissions '
          'it needs to also appear when you lock the phone outside the app.',
    ),
    ReleaseNoteItem(
      icon: Icons.picture_in_picture_alt_rounded,
      titlePt: 'Letra flutuante à sua medida',
      bodyPt:
          'Redimensione pelo canto na largura e na altura, e ajuste a letra '
          'com A−/A+. Depois de 7 segundos sem toques, ela fica transparente.',
      titleEn: 'Floating lyrics your way',
      bodyEn:
          'Resize from the corner in width and height, and change the text '
          'size with A−/A+. After 7 seconds without touches it turns '
          'transparent.',
    ),
    ReleaseNoteItem(
      icon: Icons.unfold_less_rounded,
      titlePt: 'Recolher os controles na letra',
      bodyPt:
          'Toque na alça ou deslize para baixo para a letra ocupar a tela '
          'inteira; deslize para cima para voltar aos controles.',
      titleEn: 'Collapse controls on lyrics',
      bodyEn:
          'Tap the handle or swipe down so lyrics fill the screen; swipe up '
          'to bring the controls back.',
    ),
  ],
  fixesPt: const [
    'Os tutoriais guiados podem ser pulados a qualquer momento.',
    'O menu da letra segue o tema do app (claro no modo Claro).',
    'A letra flutuante sempre mostra a linha cantada, sem ficar cortada.',
    'Botões de reprodução com animação de toque mais suave, em todos os '
        'estilos.',
    'Na tela Tocando agora, deslizar a capa devagar já troca de música '
        'de verdade.',
  ],
  fixesEn: const [
    'Guided tutorials can be skipped at any time.',
    'The lyrics menu follows the app theme (light in Light mode).',
    'Floating lyrics always show the sung line, never cut off.',
    'Smoother tap animation on playback buttons, in every style.',
    'Slowly swiping the cover on Now playing now really changes the song.',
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
