import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:constanza_player/presentation/widgets/tutorial/tutorial.dart';

/// Módulos com tutorial guiado. O nome do enum é guardado (não renomear).
enum TutorialModule {
  firstRun,
  home,
  songs,
  playlists,
  search,
  nowPlaying,
  lyrics,
  equalizer,
  moments,
  recap,
  settings,
}

/// Ids das âncoras usadas pelos passos (ver [TutorialAnchor]).
abstract final class TutorialAnchors {
  static const homeSpotlight = 'home.spotlight';
  static const homeShuffle = 'home.shuffle';
  static const homeAlbums = 'home.albums';
  static const homePickFolders = 'home.pickFolders';
  static const foldersApply = 'folders.apply';
  static const albumsFirst = 'albums.first';
  static const foldersFirst = 'folders.first';
  static const momentsHeader = 'moments.header';
  static const momentsFirst = 'moments.first';
  static const recapHero = 'recap.hero';
  static const recapShare = 'recap.share';
  static const settingsCategories = 'settings.categories';
  static const settingsEqualizer = 'settings.equalizer';
  static const settingsMusicFolders = 'settings.musicFolders';
}

bool _pt(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'pt';

/// Textos dos botões e do contador do cartão.
({
  String next,
  String back,
  String skip,
  String done,
  String skipStep,
  String skipTitle,
  String skipBody,
  String skipConfirm,
  String cancel,
  String Function(int, int) counter,
})
tutorialUiStrings(BuildContext context) => _pt(context)
    ? (
        next: 'Seguinte',
        back: 'Anterior',
        skip: 'Saltar tutorial',
        done: 'Terminar',
        skipStep: 'Continuar',
        skipTitle: 'Saltar o tutorial?',
        skipBody:
            'Pode revê-lo quando quiser em Configurações → Tutoriais guiados.',
        skipConfirm: 'Saltar',
        cancel: 'Continuar tutorial',
        counter: (i, n) => '$i/$n',
      )
    : (
        next: 'Next',
        back: 'Back',
        skip: 'Skip tutorial',
        done: 'Finish',
        skipStep: 'Continue',
        skipTitle: 'Skip the tutorial?',
        skipBody: 'You can replay it any time in Settings → Tutorials.',
        skipConfirm: 'Skip',
        cancel: 'Keep going',
        counter: (i, n) => '$i/$n',
      );

/// Nome e descrição de cada módulo (lista em Configurações › Ajuda).
({String title, String subtitle, IconData icon}) tutorialModuleInfo(
  BuildContext context,
  TutorialModule m,
) {
  final pt = _pt(context);
  return switch (m) {
    TutorialModule.firstRun => (
      title: pt ? 'Primeiros passos' : 'First steps',
      subtitle: pt
          ? 'Músicas, leitor, letra, álbuns e pastas'
          : 'Songs, player, lyrics, albums and folders',
      icon: Icons.flag_rounded,
    ),
    TutorialModule.home => (
      title: pt ? 'Início' : 'Home',
      subtitle: pt ? 'Atalhos e modo aleatório' : 'Shortcuts and shuffle',
      icon: Icons.home_rounded,
    ),
    TutorialModule.songs => (
      title: pt ? 'Músicas' : 'Songs',
      subtitle: pt
          ? 'Selecionar várias e opções de cada música'
          : 'Selecting several and song options',
      icon: Icons.library_music_rounded,
    ),
    TutorialModule.playlists => (
      title: 'Playlists',
      subtitle: pt ? 'Criar, arrumar e partilhar' : 'Create, sort and share',
      icon: Icons.queue_music_rounded,
    ),
    TutorialModule.search => (
      title: pt ? 'Pesquisa' : 'Search',
      subtitle: pt
          ? 'Por título, artista ou álbum'
          : 'By title, artist or album',
      icon: Icons.search_rounded,
    ),
    TutorialModule.nowPlaying => (
      title: pt ? 'Leitor' : 'Player',
      subtitle: pt ? 'Controlos, fila e menu Mais' : 'Controls, queue and More',
      icon: Icons.play_circle_rounded,
    ),
    TutorialModule.lyrics => (
      title: pt ? 'Letras' : 'Lyrics',
      subtitle: pt
          ? 'Saltar, guardar e acertar o tempo'
          : 'Jump, save and fix timing',
      icon: Icons.lyrics_rounded,
    ),
    TutorialModule.equalizer => (
      title: pt ? 'Equalizador' : 'Equalizer',
      subtitle: pt
          ? 'Predefinições, bandas e efeitos'
          : 'Presets, bands and effects',
      icon: Icons.equalizer_rounded,
    ),
    TutorialModule.moments => (
      title: pt ? 'Momentos' : 'Moments',
      subtitle: pt ? 'Frases guardadas das letras' : 'Lines saved from lyrics',
      icon: Icons.bookmarks_rounded,
    ),
    TutorialModule.recap => (
      title: pt ? 'Retrospetiva' : 'Monthly recap',
      subtitle: pt
          ? 'O que mais ouviste no mês'
          : 'What you played most this month',
      icon: Icons.auto_awesome_rounded,
    ),
    TutorialModule.settings => (
      title: pt ? 'Configurações' : 'Settings',
      subtitle: pt
          ? 'Pastas, equalizador e backup'
          : 'Folders, equalizer and backup',
      icon: Icons.settings_rounded,
    ),
  };
}

/// Passos de cada módulo, no idioma da app.
List<TutorialStep> tutorialSteps(BuildContext context, TutorialModule m) {
  final pt = _pt(context);
  TutorialStep s(
    IconData icon,
    String tPt,
    String bPt,
    String tEn,
    String bEn, {
    String? anchor,
    bool action = false,
    TourExit exit = TourExit.none,
    String? buttonPt,
    String? buttonEn,
    bool free = false,
    bool extendDown = false,
    bool optional = false,
    String? group,
    Duration? patience,
    ValueListenable<bool>? ready,
  }) => TutorialStep(
    free: free,
    extendDown: extendDown,
    optional: optional,
    group: group,
    patience: patience,
    ready: ready,
    icon: icon,
    title: pt ? tPt : tEn,
    body: pt ? bPt : bEn,
    anchor: anchor,
    action: action,
    exit: exit,
    button: pt ? buttonPt : buttonEn,
  );

  return switch (m) {
    TutorialModule.home => [
      s(
        Icons.home_rounded,
        'Início',
        'Aqui aparecem a música que está a tocar, o que ouviste há pouco e o que ouves mais.',
        'Home',
        'This shows what is playing, what you played recently and what you play most.',
      ),
      s(
        Icons.auto_awesome_rounded,
        'Resumo do mês e Momentos',
        'A primeira linha abre o resumo do mês. A segunda abre as frases que guardaste das letras.',
        'Monthly recap and Moments',
        'The first row opens your monthly recap. The second opens the lines you saved from lyrics.',
        anchor: TutorialAnchors.homeSpotlight,
      ),
      s(
        Icons.shuffle_rounded,
        'Aleatório',
        'Mistura a biblioteca toda e começa a tocar.',
        'Shuffle',
        'Mixes your whole library and starts playing.',
        anchor: TutorialAnchors.homeShuffle,
      ),
    ],
    TutorialModule.songs => [
      s(
        Icons.library_music_rounded,
        'Todas as músicas',
        'A lista tem todas as músicas das pastas que escolheste. O botão de ajustes, lá em cima, muda a ordem.',
        'All songs',
        'This lists every song from the folders you picked. The settings button at the top changes the order.',
      ),
      s(
        Icons.checklist_rounded,
        'Várias de uma vez',
        'Mantém o dedo numa música e depois toca nas outras. Em baixo aparecem as opções: tocar, pôr numa playlist ou partilhar.',
        'Several at once',
        'Hold your finger on a song, then tap the others. The options appear at the bottom: play, add to a playlist or share.',
      ),
      s(
        Icons.more_vert_rounded,
        'Os três pontos',
        'Em cada música, os três pontos servem para editar o nome e a capa, abrir o álbum ou criar uma imagem para partilhar.',
        'The three dots',
        'On each song, the three dots let you edit the name and cover, open the album or make an image to share.',
      ),
    ],
    TutorialModule.playlists => [
      s(
        Icons.playlist_add_rounded,
        'Criar uma playlist',
        'Dá-lhe um nome e, se quiseres, uma descrição e uma capa tua.',
        'Make a playlist',
        'Give it a name and, if you like, a description and your own cover.',
      ),
      s(
        Icons.swipe_left_rounded,
        'Tirar uma música',
        'Dentro da playlist, arrasta a música para a esquerda.',
        'Remove a song',
        'Inside the playlist, swipe the song to the left.',
      ),
      s(
        Icons.ios_share_rounded,
        'Partilhar',
        'A playlist pode ser partilhada como imagem, no tamanho certo para o estado do WhatsApp.',
        'Share',
        'A playlist can be shared as an image sized for WhatsApp status and stories.',
      ),
    ],
    TutorialModule.search => [
      s(
        Icons.search_rounded,
        'Pesquisar',
        'Escreve parte do nome da música, do artista ou do álbum. Não precisa de estar completo nem com acentos.',
        'Search',
        'Type part of the song, artist or album name. It doesn\'t need to be complete.',
      ),
      s(
        Icons.history_rounded,
        'Pesquisas anteriores',
        'As últimas ficam guardadas por baixo da caixa de pesquisa.',
        'Earlier searches',
        'The latest ones are kept under the search box.',
      ),
    ],
    TutorialModule.nowPlaying => [
      s(
        Icons.play_circle_rounded,
        'Controlos',
        'Arrasta a barra para ir a qualquer parte da música. Os botões dos lados ligam a repetição e o aleatório.',
        'Controls',
        'Drag the bar to go anywhere in the song. The side buttons turn repeat and shuffle on.',
      ),
      s(
        Icons.queue_music_rounded,
        'O que vem a seguir',
        'A fila mostra as próximas músicas. Podes mudar a ordem ou tirar alguma.',
        'Up next',
        'The queue shows the next songs. You can reorder them or take some out.',
      ),
      s(
        Icons.more_horiz_rounded,
        'Menu Mais',
        'Temporizador para desligar, velocidade, equalizador e modo carro.',
        'More menu',
        'Sleep timer, speed, equalizer and car mode.',
      ),
    ],
    TutorialModule.lyrics => [
      s(
        Icons.lyrics_rounded,
        'Saltar para uma parte',
        'Toca numa linha e a música vai para esse ponto.',
        'Jump to a part',
        'Tap a line and the song goes to that point.',
      ),
      s(
        Icons.bookmark_add_rounded,
        'Guardar uma frase',
        'Mantém o dedo numa linha para a guardar nos Momentos ou partilhar como imagem.',
        'Save a line',
        'Hold your finger on a line to save it to Moments or share it as an image.',
      ),
      s(
        Icons.av_timer_rounded,
        'Letra adiantada ou atrasada',
        'Acerta o tempo no menu da letra. O acerto fica guardado só para esta música.',
        'Lyrics early or late',
        'Fix the timing from the lyrics menu. It is saved for this song only.',
      ),
    ],
    TutorialModule.equalizer => [
      s(
        Icons.equalizer_rounded,
        'Predefinições ou à mão',
        'Escolhe uma predefinição, como Rock ou Voz, ou mexe em cada banda.',
        'Presets or by hand',
        'Pick a preset, like Rock or Vocal, or move each band yourself.',
      ),
      s(
        Icons.surround_sound_rounded,
        'Efeitos',
        'Reforço de graves e som 3D/8D. Com colunas do telemóvel nota-se pouco; com auscultadores nota-se bem.',
        'Effects',
        'Bass boost and 3D/8D sound. You barely notice them on the phone speaker, but you will on headphones.',
      ),
    ],
    TutorialModule.moments => [
      s(
        Icons.bookmarks_rounded,
        'Frases guardadas',
        'Cada cartão é uma linha de uma letra, com o ponto da música onde aparece.',
        'Saved lines',
        'Each card is a lyric line, with the point in the song where it plays.',
        anchor: TutorialAnchors.momentsHeader,
      ),
      s(
        Icons.open_in_full_rounded,
        'Abrir',
        'Toca num cartão para lhe dar um nome, ouvir a partir dali ou abrir a letra.',
        'Open',
        'Tap a card to name it, play from there or open the lyrics.',
        anchor: TutorialAnchors.momentsFirst,
      ),
      s(
        Icons.library_add_check_rounded,
        'Partilhar várias',
        'Mantém o dedo num cartão, toca nos outros e partilha-os juntos numa imagem.',
        'Share several',
        'Hold a card, tap the others and share them together in one image.',
      ),
    ],
    TutorialModule.recap => [
      s(
        Icons.auto_awesome_rounded,
        'O teu mês',
        'Quanto tempo ouviste e a comparação com o mês anterior.',
        'Your month',
        'How long you listened and how it compares with last month.',
        anchor: TutorialAnchors.recapHero,
      ),
      s(
        Icons.ios_share_rounded,
        'Partilhar',
        'Há três imagens: o resumo, o artista do mês e a frase que mais ouviste.',
        'Share',
        'There are three images: the summary, the artist of the month and the line you heard most.',
        anchor: TutorialAnchors.recapShare,
      ),
    ],
    TutorialModule.settings => [
      s(
        Icons.folder_open_rounded,
        'Pastas',
        'As opções estão agrupadas. Toca numa linha para ver o que tem dentro.',
        'Folders',
        'Options are grouped. Tap a row to see what is inside.',
        anchor: TutorialAnchors.settingsCategories,
      ),
      s(
        Icons.cloud_sync_rounded,
        'Cópia de segurança',
        'Em Dados e backup guardas tudo num ficheiro, incluindo as letras. Em Ajuda podes rever estas explicações.',
        'Backup',
        'Under Data and backup you save everything to one file, lyrics included. Under Help you can see these tips again.',
      ),
    ],
    TutorialModule.firstRun => [
      s(
        Icons.flag_rounded,
        'Antes de começares',
        'Vou mostrar-te onde estão as coisas principais. Toca só no que estiver iluminado; o resto do ecrã fica bloqueado até ao fim. São uns dois minutos.',
        'Before you start',
        'Here is where the main things are. Tap only what is highlighted; the rest of the screen stays locked until the end. It takes about two minutes.',
        buttonPt: 'Vamos lá',
        buttonEn: 'Let\'s go',
      ),
      // Primeira abertura: a biblioteca ainda não tem pastas.
      s(
        Icons.folder_open_rounded,
        'Onde estão as músicas?',
        'Primeiro diz-nos quais pastas guardam as músicas. Toca em Selecionar pastas.',
        'Where is your music?',
        'First, tell the app which folders hold your music. Tap Pick folders.',
        anchor: TutorialAnchors.homePickFolders,
        action: true,
        group: 'folders',
        patience: const Duration(seconds: 15),
      ),
      s(
        Icons.check_box_rounded,
        'Marca as pastas',
        'Estas são as pastas com áudio no telemóvel. Toca no quadrado das que têm músicas. Quando acabares, toca em Seguinte.',
        'Tick your folders',
        'These are the folders with audio on your phone. Tap the box next to the ones with music. When you are done, tap Next.',
        anchor: TutorialAnchors.foldersFirst,
        free: true,
        extendDown: true,
        group: 'folders',
        patience: const Duration(seconds: 25),
        ready: TutorialSignals.foldersSelected,
      ),
      s(
        Icons.done_rounded,
        'Aplicar',
        'Toca em Aplicar. A app vai ler as músicas dessas pastas; pode demorar uns segundos.',
        'Apply',
        'Tap Apply. The app will read the songs in those folders; it can take a few seconds.',
        anchor: TutorialAnchors.foldersApply,
        action: true,
        group: 'folders',
      ),
      s(
        Icons.library_music_rounded,
        'Músicas',
        'Toca em Músicas, na barra de baixo.',
        'Songs',
        'Tap Songs in the bottom bar.',
        anchor: 'nav.1',
        action: true,
        patience: const Duration(seconds: 10),
      ),
      s(
        Icons.play_arrow_rounded,
        'Escolhe uma música',
        'Toca nesta para começar a ouvir.',
        'Pick a song',
        'Tap this one to start listening.',
        anchor: 'songs.first',
        action: true,
        // A biblioteca pode ainda estar a ser lida depois de Aplicar.
        patience: const Duration(seconds: 40),
      ),
      s(
        Icons.open_in_full_rounded,
        'A música que está a tocar',
        'Esta barra fica sempre aqui em baixo. Toca nela para abrir o leitor.',
        'What is playing',
        'This bar always stays at the bottom. Tap it to open the player.',
        anchor: 'miniPlayer',
        action: true,
      ),
      s(
        Icons.lyrics_rounded,
        'Letra',
        'Toca aqui para ver a letra. Se a música ainda não tiver, a app procura-a na internet.',
        'Lyrics',
        'Tap here to see the lyrics. If the song has none yet, the app looks them up online.',
        anchor: 'np.lyrics',
        action: true,
      ),
      s(
        Icons.bookmark_add_rounded,
        'Guardar uma frase',
        'Tocar numa linha faz a música saltar para esse ponto. Se mantiveres o dedo numa linha, podes guardá-la nos Momentos.',
        'Save a line',
        'Tapping a line makes the song jump there. Hold your finger on a line to save it to Moments.',
        exit: TourExit.back,
        buttonPt: 'Voltar ao leitor',
        buttonEn: 'Back to player',
      ),
      s(
        Icons.more_horiz_rounded,
        'Mais opções',
        'Toca em Mais. É aqui que estão a velocidade e o equalizador.',
        'More options',
        'Tap More. Speed and the equalizer are in here.',
        anchor: 'np.more',
        action: true,
      ),
      s(
        Icons.equalizer_rounded,
        'Equalizador',
        'Toca em Equalizador.',
        'Equalizer',
        'Tap Equalizer.',
        anchor: 'np.moreEq',
        action: true,
      ),
      s(
        Icons.tune_rounded,
        'Ajuste rápido',
        'Isto é o ajuste rápido. Para ver todas as bandas, toca em Equalizador completo.',
        'Quick adjust',
        'This is the quick adjust. To see every band, tap Full equalizer.',
        anchor: 'eq.full',
        action: true,
      ),
      s(
        Icons.tune_rounded,
        'Equalizador completo',
        'Aqui estão as 10 bandas, as predefinições e o som 3D/8D. O que mudares vale para todas as músicas.',
        'Full equalizer',
        'Here are the 10 bands, the presets and 3D/8D sound. Whatever you change applies to every song.',
        exit: TourExit.home,
        buttonPt: 'Voltar ao Início',
        buttonEn: 'Back to Home',
      ),
      s(
        Icons.album_rounded,
        'Álbuns',
        'Toca em Ver tudo, ao lado de Álbuns.',
        'Albums',
        'Tap See all, next to Albums.',
        anchor: TutorialAnchors.homeAlbums,
        action: true,
      ),
      s(
        Icons.album_rounded,
        'Escolhe um álbum',
        'Toca num álbum para ver as músicas dele.',
        'Pick an album',
        'Tap an album to see its songs.',
        anchor: TutorialAnchors.albumsFirst,
        action: true,
      ),
      s(
        Icons.queue_music_rounded,
        'Dentro do álbum',
        'Podes tocar o álbum todo ou escolher uma música. Artistas e géneros funcionam da mesma maneira.',
        'Inside the album',
        'You can play the whole album or pick one song. Artists and genres work the same way.',
        exit: TourExit.home,
        buttonPt: 'Voltar ao Início',
        buttonEn: 'Back to Home',
      ),
      s(
        Icons.settings_rounded,
        'Configurações',
        'Agora toca em Configurações.',
        'Settings',
        'Now tap Settings.',
        anchor: 'nav.4',
        action: true,
      ),
      s(
        Icons.library_music_rounded,
        'Biblioteca',
        'Toca em Biblioteca.',
        'Library',
        'Tap Library.',
        anchor: 'settings.folder.library',
        action: true,
      ),
      s(
        Icons.folder_rounded,
        'Pastas de música',
        'Toca aqui para escolher de que pastas vêm as músicas.',
        'Music folders',
        'Tap here to choose which folders your music comes from.',
        anchor: TutorialAnchors.settingsMusicFolders,
        action: true,
      ),
      s(
        Icons.checklist_rounded,
        'Escolher as pastas',
        'Marca as pastas que queres na biblioteca e desmarca as outras. Tocar no nome de uma pasta deixa escolher músicas soltas. Depois de mudares alguma coisa, aparece o botão Aplicar alterações.',
        'Choosing folders',
        'Tick the folders you want in your library and untick the rest. Tapping a folder name lets you pick single songs. Once you change something, the Apply changes button appears.',
        anchor: TutorialAnchors.foldersFirst,
        buttonPt: 'Percebi',
        buttonEn: 'Got it',
      ),
      s(
        Icons.check_circle_rounded,
        'Pronto',
        'Já conheces o essencial. Se quiseres ver isto outra vez, está em Configurações › Ajuda.',
        'All done',
        'You know the basics now. To see this again, go to Settings › Help.',
        exit: TourExit.home,
        buttonPt: 'Terminar',
        buttonEn: 'Finish',
      ),
    ],
  };
}

/// Módulos que um tutorial já explica: ficam marcados como vistos com ele,
/// para não repetirem a mesma coisa logo a seguir.
List<TutorialModule> coveredBy(TutorialModule m) => switch (m) {
  TutorialModule.firstRun => const [
    TutorialModule.home,
    TutorialModule.songs,
    TutorialModule.nowPlaying,
    TutorialModule.lyrics,
    TutorialModule.equalizer,
    TutorialModule.settings,
  ],
  _ => const [],
};
