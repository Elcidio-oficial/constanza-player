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
  version: '1.8.4',
  date: DateTime(2026, 11, 21),
  highlights: const [
    ReleaseNoteItem(
      icon: Icons.threesixty_rounded,
      titlePt: 'Som 3D e 8D',
      bodyPt:
          'O 3D põe a música em colunas virtuais à sua frente; o 8D faz o som '
          'girar à volta da cabeça. Melhor com auscultadores.',
      titleEn: '3D and 8D sound',
      bodyEn:
          '3D places the music on virtual speakers in front of you; 8D makes '
          'it circle your head. Best with headphones.',
    ),
    ReleaseNoteItem(
      icon: Icons.equalizer_rounded,
      titlePt: 'Equalizador profissional',
      bodyPt:
          '10 bandas com curva de resposta, pré-amplificador e limitador: '
          'pode subir os graves sem o som distorcer.',
      titleEn: 'Pro equalizer',
      bodyEn:
          '10 bands with a response curve, preamp and limiter: boost the bass '
          'without distortion.',
    ),
    ReleaseNoteItem(
      icon: Icons.auto_awesome_rounded,
      titlePt: 'Retrospetiva do mês',
      bodyPt:
          'Horas ouvidas, músicas e artistas favoritos e a frase que mais '
          'ouviu, em cartões prontos a partilhar.',
      titleEn: 'Monthly recap',
      bodyEn:
          'Hours listened, top songs and artists and the line you heard the '
          'most, as cards ready to share.',
    ),
    ReleaseNoteItem(
      icon: Icons.bookmarks_rounded,
      titlePt: 'Momentos',
      bodyPt:
          'Toque longo numa linha da letra para a guardar e voltar a ouvi-la '
          'exatamente nesse ponto.',
      titleEn: 'Moments',
      bodyEn:
          'Long-press a lyric line to save it and hear it again from that '
          'exact point.',
    ),
  ],
  fixesPt: const [
    'Posters partilhados em 2K (1440×2560), muito mais nítidos.',
    'Ao partilhar um artista, o poster usa a foto do artista.',
    '"Ir para o artista" em músicas com vários artistas deixa escolher qual '
        'abrir.',
    'A barra de progresso do mini leitor segue a cor da capa.',
    'Os botões tocar, anterior e próxima dos widgets funcionam com o app '
        'fechado, sem o abrir.',
    'Arranque mais rápido, sem a animação de abertura.',
    'Aviso dentro do app quando há uma nova versão na Play Store.',
    'Modo claro em todo o app e widgets redesenhados.',
    'Os widgets Grande e Capa passam a 4 colunas e ajustam-se quando '
        'estreitos.',
    'Animação mais suave no widget de letras.',
    'Posters de letra legíveis no tom claro.',
    'Reprodução mais estável, sem falhas com o equalizador ligado.',
  ],
  fixesEn: const [
    'Shared posters in 2K (1440×2560), much sharper.',
    'Sharing an artist now uses the artist photo on the poster.',
    '"Go to artist" on songs with several artists lets you pick which one.',
    'The mini player progress bar follows the cover color.',
    'The widgets\' play, previous and next buttons work with the app closed, '
        'without opening it.',
    'Faster startup, without the opening animation.',
    'In-app notice when a new version is available on the Play Store.',
    'Light mode across the app and redesigned widgets.',
    'The Large and Cover widgets are now 4 columns wide and adapt when '
        'narrow.',
    'Smoother animation in the lyrics widget.',
    'Lyrics posters are readable in light tone.',
    'More stable playback, no glitches with the equalizer on.',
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
